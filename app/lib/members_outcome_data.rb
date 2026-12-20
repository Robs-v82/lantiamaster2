# Reglas compartidas de la ficha de resultados (vista manual y API de consulta).
# La vista members_outcome y MemberOutcomeSerializer usan este módulo para que
# ambas muestren exactamente la misma información.
module MembersOutcomeData
  extend self

  def helpers
    ApplicationController.helpers
  end

  # Organización que se muestra en la ficha: criminal_link si existe; si no, organization.
  def cartel(member)
    member.criminal_link.presence || member.organization
  end

  # Designación del Departamento de Estado de la organización mostrada.
  # Regresa: { status: "designated"|"not_linked"|"no_cartel", source: "self"|"parent"|"ally", relation: "subordinate_to"|"allied_to"|nil, name:, date: }
  def designation(member)
    designation_for_org(cartel(member))
  end

  def designation_for_org(c)
    return { status: "no_cartel" } if c.nil?

    if c.designation
      return { status: "designated", source: "self", relation: nil, name: c.name, date: c.designation_date }
    end

    ancestor = helpers.designated_ancestor_for(c)
    if ancestor.present?
      return { status: "designated", source: "parent", relation: "subordinate_to", name: ancestor.name, date: ancestor.designation_date }
    end

    if c.allies.present?
      ally = Organization.where(id: c.allies).select(&:designation).first
      if ally.present?
        return { status: "designated", source: "ally", relation: "allied_to", name: ally.name, date: ally.designation_date }
      end
    end

    { status: "not_linked" }
  end

  # Fila "Designación del Departamento de Estado" tal como se muestra en la ficha.
  # Involucrados: designación de la organización mostrada.
  # Expuestos: designación de la única organización relacionada; si no hay relaciones, la de la organización mostrada
  # (solo si tiene nombre y no es "Por definir"). Regresa nil si la ficha no muestra la fila.
  def state_designation(member)
    if member.involved != false
      d = designation(member)
      return d.merge(organization: cartel(member)&.name)
    end

    rels = relationships(member)
    if rels.any?
      names = rels.map do |rel|
        other = rel.member_a_id == member.id ? rel.member_b : rel.member_a
        other&.criminal_link_id.present? ? other.criminal_link&.name.to_s.strip : other&.organization&.name.to_s.strip
      end.reject(&:blank?).uniq
      name = names.size == 1 ? names.first : nil
      return nil if name.blank? || name == "Por definir"
      org = Organization.find_by(name: name)
      return designation_for_org(org).merge(organization: name)
    end

    c = cartel(member)
    return nil unless c&.name.present? && c.name != "Por definir"
    designation(member).merge(organization: c.name)
  end

  # Versión en texto plano de la designación (para el PDF). Mismas frases que state_designation_html en la vista.
  def designation_text(d)
    return I18n.t("members_outcome.not_linked_designated") unless d[:status] == "designated"

    date = d[:date]&.strftime("%d/%m/%Y")
    terrorist = I18n.t("members_outcome.designated_terrorist")
    if d[:source] == "self"
      [terrorist, date].compact.join("\n")
    else
      tipo = d[:relation] == "subordinate_to" ? I18n.t("members_outcome.relation.subordinate_to") : I18n.t("members_outcome.relation.allied_to")
      [I18n.t("members_outcome.linked_org", type: tipo, name: d[:name]), terrorist, date].compact.join("\n")
    end
  end

  # ¿La organización del member es distinta de su criminal_link?
  def org_differs_from_link?(member)
    member.organization_id.present? && member.criminal_link_id.present? && member.organization_id != member.criminal_link_id
  end

  # Nombre de la organización del member solo cuando difiere del criminal_link (para mostrar como 2da línea).
  def org_name_if_distinct(member)
    return [] unless org_differs_from_link?(member)
    name = member.organization&.name.to_s.strip
    name.present? ? [name] : []
  end

  # Regidor: "Funcionario municipal" y, si aplica, "en Municipio, Estado".
  def municipal_official_line(member)
    text = I18n.t("members_outcome.labels.municipal_official")
    if org_differs_from_link?(member)
      muni = member.organization&.county&.name.to_s.strip
      st   = member.organization&.county&.state&.shortname.to_s.strip
      text += " " + I18n.t("members_outcome.in_place", place: "#{muni}, #{st}") if muni.present? && st.present?
    end
    text
  end

  # Rol o vínculo con la organización (members involved = true).
  # Regresa: { label:, lines: [] }
  def role_in_org(member)
    cr = member.criminal_role.to_s.strip.presence
    role_name = member.role&.name.to_s.strip
    no_appts = member.appointments.empty?
    lines = []

    if cr == "Autoridad vinculada" && no_appts && role_name == "Regidor"
      lines << municipal_official_line(member)
    end

    if cr == "Autoridad vinculada" && no_appts && role_name.present? &&
       role_name != "Regidor" && !["Autoridad vinculada", "Autoridad cooptada"].include?(role_name)
      lines << [role_name, *org_name_if_distinct(member)].join(", ")
    end

    if cr == "Socio"
      lines.concat(org_name_if_distinct(member))
    end

    { label: label_for(cr), lines: lines }
  end

  # Rol o vínculo con el crimen organizado (members involved = false).
  # Regresa: { label:, lines: [] }
  def role_in_crime(member)
    cr = member.criminal_role.to_s.strip.presence
    role_name = member.role&.name.to_s.strip
    no_appts = member.appointments.empty?
    lines = []

    if cr == "Servicios lícitos"
      extra = []
      extra << role_name if role_name.present? && role_name != "Servicios lícitos"
      extra.concat(org_name_if_distinct(member))
      lines << extra.join(", ") if extra.any?
    end

    if cr == "Autoridad expuesta" && no_appts && role_name == "Regidor"
      lines << municipal_official_line(member)
    end

    if cr == "Autoridad expuesta" && no_appts && role_name.present? && role_name != "Regidor" && role_name != cr
      lines << [role_name, *org_name_if_distinct(member)].join(", ")
    end

    { label: label_for(cr), lines: lines }
  end

  def label_for(cr)
    cr ? helpers.outcome_label(cr) : I18n.t("members_outcome.labels.undefined")
  end

  # Relaciones de un member donde ambos extremos tienen hits (misma condición de la ficha).
  def relationships(member)
    MemberRelationship
      .includes(
        member_a: [:role, :organization, :criminal_link],
        member_b: [:role, :organization, :criminal_link]
      )
      .where("member_a_id = :id OR member_b_id = :id", id: member.id)
      .where(<<~SQL)
        EXISTS (
          SELECT 1
          FROM hits_members hm
          WHERE hm.member_id = member_relationships.member_a_id
        )
        AND EXISTS (
          SELECT 1
          FROM hits_members hm
          WHERE hm.member_id = member_relationships.member_b_id
        )
      SQL
      .to_a
  end

  # Vínculos probables (members involved = false).
  # Regresa: [{ relation:, name:, group:, organization: }]
  def probable_links(member)
    return [] unless member.involved == false

    relationships(member).map do |rel|
      if rel.member_a_id == member.id
        other = rel.member_b
        relation = helpers.link_label(rel.role_a_gender)
      else
        other = rel.member_a
        relation = helpers.link_label(rel.role_b_gender)
      end

      other_group = other&.criminal_role.presence
      other_org =
        if other&.criminal_link_id.present?
          other.criminal_link&.name.to_s.strip
        else
          other&.organization&.name.to_s.strip
        end
      other_org = I18n.t("members_outcome.criminal_org_tbd") if other_org == "Por definir"

      {
        relation: relation.to_s.strip,
        name: [other&.firstname, other&.lastname1, other&.lastname2].map { |x| x.to_s.strip }.reject(&:blank?).join(" "),
        group: other_group.present? ? helpers.outcome_label(other_group) : nil,
        organization: other_org.presence
      }
    end
  end

  # Hits de personas relacionadas (solo members involved = false con relaciones).
  # Regresa: [[hit, member_dueño], ...] sin duplicar por link, sin los links que ya tiene el member, ordenados desc.
  def related_hits(member)
    return [] unless member.involved == false

    rels = relationships(member)
    return [] if rels.empty?

    base_links = member.hits.map(&:link).compact
    others = rels.map { |rel| rel.member_a_id == member.id ? rel.member_b : rel.member_a }.compact.uniq

    owner = {}
    hits = others.flat_map { |m| m.hits.to_a.map { |h| owner[h.id] ||= m; h } }
    hits = hits.select { |h| h.link.present? && !base_links.include?(h.link) }
    hits.uniq { |h| h.link }
        .sort_by { |h| h.date || Date.new(1, 1, 1) }
        .reverse
        .map { |h| [h, owner[h.id]] }
  end

  # CURP completa del member (nil si no tiene).
  def curp_data(member)
    c = member.curp
    return nil if c.nil?

    {
      number: c.curp,
      nationality: Curp.formato(c.nacionalidad),
      birth_state: Curp.formato(c.entidad_nacimiento),
      proof_document: Curp.formato(c.documento_probatorio),
      registry_year: c.anio_registro,
      act_number: c.numero_acta,
      registry_state: Curp.formato(c.entidad_registro),
      registry_municipality: Curp.formato(c.municipio_registro)
    }
  end

  # Designación OFAC (nil si no aplica).
  def ofac_data(member)
    return nil unless member.ofac_designation? || member.ofac_ent_num.present?

    { listed: member.ofac_designation? ? true : false, folio: member.ofac_ent_num.presence }
  end
end
