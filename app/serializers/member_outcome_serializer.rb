class MemberOutcomeSerializer

  def initialize(member, rolegroup:, input_norm: nil)
    @m = member
    @rolegroup = rolegroup
    @input_norm = input_norm
  end

  def as_json(*)
    {
      id: @m.id,
      # media_score: @m.media_score,
      firstname: @m.firstname,
      lastname1: @m.lastname1,
      lastname2: @m.lastname2,
      exact_match: exact_match_payload,
      alias: (@m.alias || []),
      birthday: birthday_payload,
      gender: @m.genero_texto,
      fake_identities: @m.fake_identities.map { |fi| { firstname: fi.firstname, lastname1: fi.lastname1, lastname2: fi.lastname2 } },
      curp: MembersOutcomeData.curp_data(@m),
      ofac: MembersOutcomeData.ofac_data(@m),
      titles: titles_payload,
      classification: { involved: @m.involved },
      rolegroup: @rolegroup,
      role_in_org: role_in_org_payload,
      role_in_crime: role_in_crime_payload,
      cartel: cartel_payload,
      cartel_designation: cartel_designation_payload,
      state_designation: state_designation_payload,
      probable_links: MembersOutcomeData.probable_links(@m),
      notes: @m.notes.map(&:story),
      appointments: appointments_payload,
      hits: hits_payload,
      related_hits: related_hits_payload
    }
  end

  private

  def role_in_org_payload
    return nil unless @m.involved != false
    data = MembersOutcomeData.role_in_org(@m)
    { label: data[:label], lines: data[:lines] }
  end

  def role_in_crime_payload
    return nil unless @m.involved == false
    data = MembersOutcomeData.role_in_crime(@m)
    { label: data[:label], lines: data[:lines] }
  end

  # Fila "Designación del Departamento de Estado" tal como la muestra la ficha (nil si no aplica)
  def state_designation_payload
    d = MembersOutcomeData.state_designation(@m)
    return nil if d.nil?

    {
      organization: d[:organization],
      status: d[:status],
      source: d[:source],
      relation: d[:relation],
      name: d[:name],
      date: d[:date]&.strftime("%Y-%m-%d")
    }
  end

  def related_hits_payload
    MembersOutcomeData.related_hits(@m).map do |hit, owner|
      {
        member: owner&.fullname,
        date: hit.date&.strftime("%Y-%m-%d"),
        link: hit.link.presence,
        county: hit.town&.county&.name.presence,
        state_shortname: hit.town&.county&.state&.shortname.presence
      }
    end
  end

  def birthday_payload
    return nil if @m.birth_text.nil?
    if @m.birthday?
      { approx: false, date: @m.birthday.strftime("%Y-%m-%d") }
    else
      { approx: true, years: @m.birth_year_range }
    end
  end

  def titles_payload
    @m.titles.map do |t|
      {
        license_number: t.legacy_id,
        license_type: t.type,
        profession: t.profesion,
        institution: t.organization&.name,
        year: t.year&.name
      }
    end
  end

  def cartel
    @m.criminal_link.presence || @m.organization
  end

  def cartel_payload
    c = cartel
    { id: c&.id, name: c&.name }
  end

  def cartel_designation_payload
    d = MembersOutcomeData.designation(@m)
    case d[:status]
    when "no_cartel"
      { status: "no_cartel" }
    when "designated"
      payload = { status: "designated", source: d[:source], name: d[:name], date: d[:date]&.strftime("%Y-%m-%d") }
      payload[:relation] = (d[:relation] == "subordinate_to" ? "subordinada a" : "aliada a") if d[:relation]
      payload
    else
      { status: "Organización sin vínculos de alianza o subordinación a cárteles designados como terroristas." }
    end
  end

  def appointments_payload
    appts = @m.appointments.to_a
    dedup = MembersOutcomeUtils.dedup_appointments_for_view(appts)

    dedup.sort_by { |(_a, s, e)| [s || Date.new(1,1,1), e || Date.new(9999,12,31)] }.map do |appt, s, e|
      {
        id: appt.id,
        role: appt.role&.name,
        organization: appt.organization&.name,
        span_label: (s.present? || e.present?) ? MembersOutcomeUtils.appt_span_label(s, e) : nil
      }
    end
  end

  def hits_payload
    @m.hits.sort_by { |h| h.date || Date.new(1,1,1) }.reverse.map do |hit|
      {
        date: hit.date&.strftime("%Y-%m-%d"),
        link: hit.link.presence,
        county: hit.town&.county&.name.presence,
        state_shortname: hit.town&.county&.state&.shortname.presence
      }
    end
  end

  def exact_match_payload
    return nil unless @input_norm.present?

    if @input_norm[:mode] == :name
      input = @input_norm[:name]
      return false if input.blank?

      candidates = [normalize(@m.fullname)] +
        @m.fake_identities.map { |fi| normalize(fi.fullname) }

      candidates.any? { |c| c.present? && c == input }
    else
      f  = @input_norm[:firstname]
      l1 = @input_norm[:lastname1]
      l2 = @input_norm[:lastname2]
      return false if f.blank? || l1.blank? || l2.blank?

      # match contra nombre principal
      main_ok =
        normalize(@m.firstname) == f &&
        normalize(@m.lastname1) == l1 &&
        normalize(@m.lastname2) == l2

      return true if main_ok

      # match contra identidades alternativas
      @m.fake_identities.any? do |fi|
        next false if fi.firstname.blank? || fi.lastname1.blank? || fi.lastname2.blank?
        normalize(fi.firstname) == f &&
        normalize(fi.lastname1) == l1 &&
        normalize(fi.lastname2) == l2
      end
    end
  end

  def normalize(s)
    I18n.transliterate(s.to_s.strip.downcase)
  end

end