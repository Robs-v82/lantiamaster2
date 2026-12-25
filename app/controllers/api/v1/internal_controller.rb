#
# Copia íntegra de las acciones de EasyHits / EasyMembers (DatasetsController),
# adaptadas SOLO en:
#   - session[:message] + redirect_to  →  render json (ok / error)
#   - session[:user_id] / current_user →  current_api_user (API key)
#   - params[:hit] / params[:easy_member] se reciben igual (mismos nombres de campos)
#   - acceso restringido a ApplicationController::ADMIN_EMAILS
# La lógica de negocio (validaciones, legacy_id, national, respaldo, match de members,
# involved, criminal_role, criminal_link, género, Regidor/Alcalde, reclasificación,
# vínculos recíprocos/femeninos) NO cambia.

require "securerandom"
require "uri"
require "csv"
require "ostruct"

module Api
  module V1
    class InternalController < BaseController
      before_action :require_internal_admin!

      # ==========================================================
      # POST /api/v1/internal/hits      (copia de datasets#create_easy_hit)
      # params: hit[date, title, link, location_code, pdf]
      # ==========================================================
      def create_hit
        errors = []
        snapshots_ok = 0
        snapshots_fail = 0

        date  = Date.parse(easy_hit_params[:date]) rescue nil
        title = easy_hit_params[:title].to_s.strip
        link  = easy_hit_params[:link].to_s.strip
        location_code = easy_hit_params[:location_code].to_s.strip

        # Validación: fecha
        if date.nil?
          errors << "Fecha inválida"
        end

        # Validación: link único y presente
        existing_hit = nil
        if link.blank?
          errors << "Link vacío"
        elsif (existing_hit = Hit.find_by(link: link))
          errors << "El link ya existe (Hit ##{existing_hit.id})"
        end

        # Validación: location_code (County.full_code o STATE:<code>)
        if location_code.blank?
          errors << "Selecciona un municipio o estado de la lista"
        end

        if errors.any?
          return render json: { ok: false, errors: errors, existing_hit: hit_json(existing_hit) }, status: :unprocessable_entity
        end

        # Resolver town_id a partir de County.full_code o State.code
        town_id = nil

        if location_code.start_with?("STATE:")
          state_code = location_code.split("STATE:").last
          town_full_code = "#{state_code}0000000"
          town_id = Town.find_by(full_code: town_full_code)&.id
          if town_id.nil?
            return render json: { ok: false, errors: ["No se encontró el town del estado (full_code=#{town_full_code})."] }, status: :unprocessable_entity
          end
        else
          # County.full_code (ej: 14094) → town "Sin definir" (140940000)
          county_full_code = location_code
          town_full_code = "#{county_full_code}0000"
          town_id = Town.find_by(full_code: town_full_code)&.id
          if town_id.nil?
            return render json: { ok: false, errors: ["No se encontró el town del municipio (full_code=#{town_full_code})."] }, status: :unprocessable_entity
          end
        end

        domain = begin
          URI.parse(link).host.to_s.sub(/\Awww\./, "")
        rescue
          ""
        end

        user = current_api_user
        initials =
          if user&.respond_to?(:member) && user.member
            [
              user.member.firstname.to_s[0],
              user.member.lastname1.to_s[0]
            ].compact.join.upcase
          else
            "XX"
          end

        date_part = date.strftime("%Y%m%d")
        rand_part = SecureRandom.random_number(100).to_s.rjust(2, "0")
        domain_part = domain.gsub(/[^a-zA-Z0-9]/, "").downcase.first(20)

        legacy_id = "#{domain_part}_#{date_part}_#{initials}_#{rand_part}"

        # Garantiza unicidad (por si colisiona)
        tries = 0
        while Hit.exists?(legacy_id: legacy_id) && tries < 10
          rand_part = SecureRandom.random_number(100).to_s.rjust(2, "0")
          legacy_id = "#{domain_part}_#{date_part}_#{initials}_#{rand_part}"
          tries += 1
        end

        # Crear hit
        target_hit = Hit.create!(
          legacy_id: legacy_id,
          date: date,
          title: title,
          link: link,
          town_id: town_id,
          user_id: current_api_user.id
        )

        national_media = [
          "infobae.com",
          "jornada.com.mx",
          "oem.com.mx",
          "lasillarota.com",
          "milenio.com",
          "proceso.com.mx",
          "excelsior.com.mx",
          "elfinanciero.com.mx",
          "eluniversal.com.mx",
          "eleconomista.com.mx",
          "sinembargo.mx",
          "aristeguinoticias.com",
          "reforma.com",
          "univision.com",
          "latinus.us"
        ]

        domain = begin
          URI.parse(target_hit.link.to_s).host.to_s.sub(/\Awww\./, "")
        rescue
          ""
        end

        target_hit.update_column(:national, national_media.include?(domain))

        # Snapshot: si se adjuntó el PDF, se usa; si no, se intenta descargar el link
        if easy_hit_params[:pdf].present?
          target_hit.pdf_snapshot.attach(easy_hit_params[:pdf])
          target_hit.update_columns(backup_source: "pdf", backup_status: "ok", fetch_error: nil, updated_at: Time.current)
          snapshots_ok += 1
        else
          begin
            HitSnapshotFetcher.call!(target_hit, require_members: false)
            target_hit.reload
            if target_hit.backup_status == "ok" && target_hit.fetch_error.blank? && (target_hit.raw_html.present? || target_hit.pdf_snapshot.attached?)
              snapshots_ok += 1
            else
              snapshots_fail += 1
            end
          rescue => e
            snapshots_fail += 1
            Rails.logger.warn "⚠️ SnapshotFetcher Hit ##{target_hit.id}: #{e.class} #{e.message}"
          end
        end

        target_hit.reload
        render json: {
          ok: true,
          hit: hit_json(target_hit),
          snapshots_ok: snapshots_ok,
          snapshots_fail: snapshots_fail,
          warning: (snapshots_fail > 0 ? "Falta el PDF de respaldo: súbelo con POST /api/v1/internal/hits/#{target_hit.id}/pdf_snapshot" : nil)
        }, status: :created
      end

      # ==========================================================
      # POST /api/v1/internal/hits/:hit_id/pdf_snapshot   (copia de datasets#upload_hit_pdf_snapshot)
      # params: pdf_snapshot (archivo)
      # ==========================================================
      def upload_hit_pdf_snapshot
        hit = Hit.find(params[:hit_id])
        file = params[:pdf_snapshot]

        if file.blank?
          return render json: { ok: false, errors: ["No seleccionaste ningún archivo."] }, status: :unprocessable_entity
        end

        # Validación mínima: content-type y extensión
        ct = file.content_type.to_s
        name = file.original_filename.to_s.downcase

        unless ct == "application/pdf" || name.ends_with?(".pdf")
          return render json: { ok: false, errors: ["El archivo debe ser un PDF."] }, status: :unprocessable_entity
        end

        # Adjunta el PDF
        hit.pdf_snapshot.attach(file)

        unless hit.pdf_snapshot.attached?
          return render json: { ok: false, errors: ["No se pudo adjuntar el PDF."] }, status: :unprocessable_entity
        end

        # Dejar el hit como “PDF OK” (similar a cuando el link ya es PDF)
        hit.update_columns(
          backup_source: "pdf",
          backup_status: "ok",
          fetch_error: nil,
          updated_at: Time.current
        )

        render json: { ok: true, hit: hit_json(hit.reload) }
      rescue ActiveRecord::RecordNotFound
        render json: { ok: false, errors: ["No se encontró el hit."] }, status: :not_found
      end

      # ==========================================================
      # POST /api/v1/internal/hits/:hit_id/members
      # params: member_ids[], validate_text (default true)
      #   validate_text=true  → copia de datasets#add_members_to_hits (apellido en plain_text)
      #   validate_text=false → copia de datasets#add_members_to_hits_pdf (sin validar, hits con PDF)
      # ==========================================================
      def add_members_to_hit
        hit = Hit.find(params[:hit_id])
        validate_text = params[:validate_text].to_s != "false"

        raw_ids = Array(params[:member_ids]).map(&:to_s)

        # Preserva orden, quita vacíos, y elimina duplicados manteniendo primera aparición
        ordered_ids = []
        seen = {}
        raw_ids.each do |s|
          next if s.blank?
          id = s.to_i
          next if id <= 0
          next if seen[id]
          seen[id] = true
          ordered_ids << id
        end

        if ordered_ids.empty?
          return render json: { ok: false, errors: ["No seleccionaste ningún member."] }, status: :unprocessable_entity
        end

        text_norm = normalize_es(hit.plain_text.to_s)
        members_by_id = Member.where(id: ordered_ids).index_by(&:id)

        results = []

        ordered_ids.each do |id|
          m = members_by_id[id]
          if m.nil?
            results << { member_id: id, ok: false, message: "No encontrado" }
            next
          end

          if validate_text
            last_norm = normalize_es(m.lastname1.to_s)
            ok = last_norm.present? && text_norm.include?(last_norm)
          else
            ok = true
          end

          if ok
            hit.members << m unless hit.members.exists?(m.id)
            results << { member_id: m.id, fullname: m.fullname, ok: true }
          else
            results << { member_id: m.id, fullname: m.fullname, ok: false, message: "Apellido no aparece en el texto del hit" }
          end
        end

        render json: { ok: results.all? { |r| r[:ok] }, hit_id: hit.id, results: results }
      rescue ActiveRecord::RecordNotFound
        render json: { ok: false, errors: ["No se encontró el hit."] }, status: :not_found
      end

      # ==========================================================
      # POST /api/v1/internal/members      (copia de datasets#create_easy_member)
      # params: easy_member[legacy_id, firstname, lastname1, lastname2, role_id, organization_id, alias_raw]
      # ==========================================================
      def create_member
        p = easy_member_params
        alias_raw = p[:alias_raw].to_s
        alias_list = alias_raw
          .split(";")
          .map { |s| s.strip }
          .reject(&:blank?)
          .uniq

        legacy_id = p[:legacy_id].to_s.strip
        original_fn  = normalize_caps(p[:firstname].to_s.strip)
        original_ln1 = normalize_caps(p[:lastname1].to_s.strip)
        original_ln2 = normalize_caps(p[:lastname2].to_s.strip)

        firstname, lastname1, lastname2 = corregir_nombres(original_fn, original_ln1, original_ln2)

        role = Role.find_by(id: p[:role_id])
        org  = Organization.find_by(id: p[:organization_id])
        hit  = Hit.find_by(legacy_id: legacy_id)

        unless hit.present?
          return render json: { ok: false, errors: ["Legacy ID no existe en Hits"] }, status: :unprocessable_entity
        end

        unless role.present?
          return render json: { ok: false, errors: ["Rol inválido"] }, status: :unprocessable_entity
        end

        unless org.present?
          return render json: { ok: false, errors: ["Organización inválida"] }, status: :unprocessable_entity
        end

        # 1) Buscar match exacto
        miembros_potenciales = Member.where(firstname: firstname, lastname1: lastname1, lastname2: lastname2)

        match = miembros_potenciales.find do |m|
          m.firstname == firstname && m.lastname1 == lastname1 && m.lastname2 == lastname2
        end

        # 2) Si no hay exacto, buscar similar
        match ||= Member.where.not(firstname: [nil, ""], lastname1: [nil, ""], lastname2: [nil, ""]).find do |m|
          members_similar?(m, OpenStruct.new(firstname: firstname, lastname1: lastname1, lastname2: lastname2))
        end

        role_name = role.name.to_s

        # Helpers “mini” para criminal_role (misma idea que en upload_members)
        lookup_true = {
          "Líder" => "Líder",
          "Sicario" => "Miembro",
          "Narcomenudista" => "Miembro",
          "Jefe de sicarios" => "Miembro",
          "Jefe operativo" => "Miembro",
          "Jefe de plaza" => "Miembro",
          "Jefe de célula" => "Miembro",
          "Jefe regional" => "Miembro",
          "Extorsionador" => "Miembro",
          "Traficante o distribuidor" => "Miembro",
          "Operador" => "Miembro",
          "Socio" => "Socio",
          "Abogado" => "Socio",
          "Manager" => "Socio",
          "Artista" => "Socio",
          "Músico" => "Socio",
          "Autoridad cooptada" => "Autoridad vinculada",
          "Regidor" => "Autoridad vinculada",
          "Policía" => "Autoridad vinculada",
          "Militar" => "Autoridad vinculada",
          "Alcalde" => "Autoridad vinculada",
          "Gobernador" => "Autoridad vinculada",
          "Delegado estatal" => "Autoridad vinculada",
          "Secretario de Seguridad" => "Autoridad vinculada",
          "Sin definir" => nil
        }.freeze

        lookup_false = {
          "Autoridad expuesta" => "Autoridad expuesta",
          "Regidor" => "Autoridad expuesta",
          "Policía" => "Autoridad expuesta",
          "Militar" => "Autoridad expuesta",
          "Alcalde" => "Autoridad expuesta",
          "Gobernador" => "Autoridad expuesta",
          "Delegado estatal" => "Autoridad expuesta",
          "Secretario de Seguridad" => "Autoridad expuesta",
          "Servicios lícitos" => "Servicios lícitos",
          "Abogado" => "Servicios lícitos",
          "Manager" => "Servicios lícitos",
          "Artista" => "Servicios lícitos",
          "Músico" => "Servicios lícitos",
          "Familiar" => "Familiar/allegado",
          "Sin definir" => nil
        }.freeze

        compute_criminal_role = lambda do |involved_value, rn|
          return nil if rn.blank?
          involved_value ? lookup_true[rn] : lookup_false[rn]
        end

        if match.present?
          # ====== EXISTENTE: actualizar “suave” + sumar hit ======

          case role_name
          when "Líder", "Operador", "Socio"
            match.update(role: role, involved: true)
          when "Autoridad cooptada"
            match.update(involved: true)
            match.update(criminal_link: org)
          when "Autoridad expuesta", "Regidor"
            match.update(role: role) if match.role_id.nil?
            match.update(involved: false) if match.involved.nil?
            match.update(criminal_link: org)
          else
            # No forzamos cambios
          end

          if alias_list.any?
            current_aliases = Array(match.alias).map(&:to_s)
            merged = (current_aliases + alias_list).map(&:strip).reject(&:blank?).uniq
            match.update(alias: merged)
          end

          match.hits << hit unless match.hits.exists?(hit.id)

          return render json: { ok: true, status: "existing", message: "Member existente: hit agregado", member: member_json(match.reload) }
        end

        # ====== NUEVO: crear member + sumar hit ======

        involved_value = [
          "Líder", "Operador", "Autoridad cooptada", "Socio",
          "Sicario", "Narcomenudista", "Jefe de sicarios", "Jefe operativo",
          "Jefe de plaza", "Jefe de célula", "Jefe regional",
          "Extorsionador", "Traficante o distribuidor"
        ].include?(role_name)
        criminal_role_value = compute_criminal_role.call(involved_value, role_name)

        # Estimar género (si se puede; si falla, nil)
        assignable_gender = estimate_gender(firstname)

        org_criminal_link_id = org&.criminal_link_id

        myMember = Member.create!(
          firstname: firstname,
          lastname1: lastname1,
          lastname2: lastname2,
          alias: alias_list,
          organization: org,
          role: role,
          involved: involved_value,
          criminal_role: criminal_role_value,
          gender: assignable_gender,
          criminal_link_id: org_criminal_link_id
        )

        myMember.hits << hit

        # Lógica especial para Regidor (misma idea que el CSV)
        if role_name == "Regidor" && hit.present?
          hit_date = hit.date
          county_id = hit.town&.county_id

          if county_id && hit_date.present?
            county_org_ids = Organization.where(county_id: county_id).pluck(:id)
            alcalde_role = Role.find_by(name: "Alcalde")

            alcalde = Member.where(
              organization_id: county_org_ids,
              role_id: alcalde_role&.id,
              involved: true
            ).where("start_date <= ? AND (end_date IS NULL OR end_date >= ?)", hit_date, hit_date).first

            # 🔍 BÚSQUEDA 2: Appointment como "Alcalde" en el mismo county y fecha, con involved=true
            if alcalde.blank?
              appointment_alcalde = Appointment.where("period @> ?::date", hit_date)
                .where(role_id: alcalde_role&.id)
                .where(county_id: county_id)
                .joins(:member)
                .where(members: { involved: true })
                .includes(:member)
                .first

              alcalde = appointment_alcalde&.member if appointment_alcalde.present?
            end

            if alcalde.present?
              myMember.update!(
                organization_id: alcalde.organization_id,
                criminal_link_id: alcalde.criminal_link_id
              )

              MemberRelationship.create!(
                member_a_id: alcalde.id,
                member_b_id: myMember.id,
                role_a: "Jefe",
                role_b: "Colaborador",
                role_a_gender: alcalde.gender == "FEMENINO" ? "Jefa" : "Jefe",
                role_b_gender: myMember.gender == "FEMENINO" ? "Colaboradora" : "Colaborador"
              )
            end
          end
        end

        if defined?(ReclassifyMemberCriminalRole)
          ReclassifyMemberCriminalRole.call(member: myMember)
        end

        render json: { ok: true, status: "created", message: "Member creado: hit agregado", member: member_json(myMember.reload) }, status: :created
      end

      # ==========================================================
      # POST /api/v1/internal/member_links    (copia de datasets#add_member_link)
      # params: source_member_id, target_member_id, link_type
      # ==========================================================
      def add_member_link
        member_a = Member.find_by(id: params[:source_member_id])
        member_b = Member.find_by(id: params[:target_member_id])
        role_a = params[:link_type].to_s.strip

        if member_a.nil? || member_b.nil?
          return render json: { ok: false, errors: ["No se encontró uno de los miembros"] }, status: :not_found
        end

        if member_a.id == member_b.id
          return render json: { ok: false, errors: ["No puedes crear un vínculo con el mismo miembro"] }, status: :unprocessable_entity
        end

        role_b = reciprocal_link_type(role_a)

        # Diccionario para traducir roles al femenino
        feminine_role_map = {
          "Padre" => "Madre",
          "Hijo" => "Hija",
          "Abuelo" => "Abuela",
          "Nieto" => "Nieta",
          "Tio" => "Tia",
          "Sobrino" => "Sobrina",
          "Padrino" => "Madrina",
          "Ahijado" => "Ahijada",
          "Abogado" => "Abogada",
          "Defendido" => "Defendida",
          "Jefe" => "Jefa",
          "Colaborador" => "Colaboradora",
          "Hermano" => "Hermana",
          "Compañero" => "Compañera",
          "Amigo" => "Amiga",
          "Primo" => "Prima",
          "Conyuge" => "Conyuge",
          "Pareja" => "Pareja",
          "Esposo" => "Esposa",
          "Socio" => "Socia",
          "Allegado" => "Allegada",
          "Compadre" => "Comadre",
          "Cuñado" => "Cuñada",
          "Suegro" => "Suegra",
          "Yerno" => "Nuera",
          "Asociado" => "Asociada"
        }

        # Asignar versión femenina si corresponde, o dejar el rol original
        role_a_gender = member_a.gender == "FEMENINO" ? (feminine_role_map[role_a] || role_a) : role_a
        role_b_gender = member_b.gender == "FEMENINO" ? (feminine_role_map[role_b] || role_b) : role_b

        existe = MemberRelationship.exists?(
          member_a_id: member_a.id, member_b_id: member_b.id, role_a: role_a, role_b: role_b
        ) || MemberRelationship.exists?(
          member_a_id: member_b.id, member_b_id: member_a.id, role_a: role_b, role_b: role_a
        )

        unless existe
          MemberRelationship.create!(
            member_a: member_a,
            member_b: member_b,
            role_a: role_a,
            role_b: role_b,
            role_a_gender: role_a_gender,
            role_b_gender: role_b_gender
          )
        end

        render json: { ok: true, created: !existe, role_a: role_a, role_b: role_b }
      end

      # ==========================================================
      # POST /api/v1/internal/members/:member_id/fake_identities   (copia de datasets#create_fake_identity)
      # params: firstname, lastname1, lastname2
      # ==========================================================
      def create_fake_identity
        @member = Member.find(params[:member_id])
        @fake_identity = @member.fake_identities.build(
          firstname: params[:firstname],
          lastname1: params[:lastname1],
          lastname2: params[:lastname2]
        )

        if @fake_identity.save
          render json: { ok: true, message: "Identidad falsa agregada", fake_identity: @fake_identity.slice(:id, :firstname, :lastname1, :lastname2), member_id: @member.id }, status: :created
        else
          render json: { ok: false, errors: ["Error al guardar identidad"] + @fake_identity.errors.full_messages }, status: :unprocessable_entity
        end
      rescue ActiveRecord::RecordNotFound
        render json: { ok: false, errors: ["No se encontró el member."] }, status: :not_found
      end

      # Copia de DatasetsController#merge_members (transferir hits y borrar el duplicado).
      # Omitido el bloque "Alcalde": en el original `nueva_role_id` está comentado y lanzaría NameError.
      def merge_members
        keep = Member.find(params[:keep_id])
        remove = Member.find(params[:remove_id])

        if keep.id == remove.id
          return render json: { ok: false, errors: ["keep_id y remove_id son el mismo member."] }, status: :unprocessable_entity
        end

        # Transferir hits
        remove.hits.each do |hit|
          keep.hits << hit unless keep.hits.include?(hit)
        end

        removed_id = remove.id
        remove.destroy

        render json: { ok: true, message: "Members fusionados", kept: member_json(keep.reload), removed_id: removed_id }
      rescue ActiveRecord::RecordNotFound
        render json: { ok: false, errors: ["No se encontró el member."] }, status: :not_found
      end

      private

      # NUEVO: solo usuarios administradores (misma lista que require_admin!)
      def require_internal_admin!
        unless ApplicationController::ADMIN_EMAILS.include?(current_api_user&.mail)
          render_api_error(status: :forbidden, code: "forbidden", message: "Solo administradores.")
        end
      end

      # NUEVO: respuestas JSON
      def hit_json(h)
        return nil if h.nil?
        { id: h.id, legacy_id: h.legacy_id, date: h.date, title: h.title, link: h.link, town_id: h.town_id,
          national: h.national, backup_status: h.backup_status, backup_source: h.backup_source, fetch_error: h.fetch_error }
      end

      def member_json(m)
        { id: m.id, fullname: m.fullname, alias: m.alias, gender: m.gender, role: m.role&.name, involved: m.involved,
          criminal_role: m.criminal_role, organization: m.organization&.name, criminal_link: m.criminal_link&.name,
          hits: m.hits.pluck(:legacy_id) }
      end

      # ---- Copias textuales de los helpers privados de DatasetsController ----

      def easy_hit_params
        params.require(:hit).permit(:date, :title, :link, :location_code, :pdf)
      end

      def easy_member_params
        params.require(:easy_member).permit(:legacy_id, :firstname, :lastname1, :lastname2, :role_id, :organization_id, :alias_raw)
      end

      def corregir_nombres(fn, ln1, ln2)
        if fn.to_s.strip.split.size == 1 && ln1.to_s.strip.split.size == 1 && ln2.to_s.strip.split.size == 2
          nuevo_fn = "#{fn.strip} #{ln1.strip}"
          nuevo_ln1, nuevo_ln2 = ln2.strip.split
          return [nuevo_fn, nuevo_ln1, nuevo_ln2]
        end
        [fn, ln1, ln2]
      end

      def normalize_caps(text)
        return text if text.blank?
        es_mayusculas = text == text.upcase && text.match?(/[A-ZÁÉÍÓÚÑ]/)
        es_mayusculas ? text.split.map(&:capitalize).join(" ") : text
      end

      def estimate_gender(firstname)
        return nil if firstname.blank?

        gender_file =
          if Rails.env.production?
            "/var/www/lantiamaster/shared/names_by_gender.csv"
          else
            Rails.root.join("scripts", "names_by_gender.csv").to_s
          end

        return nil unless File.exist?(gender_file)

        row = CSV.read(gender_file, headers: true).find do |r|
          r["firstname"].to_s.strip.downcase == firstname.to_s.strip.downcase
        end

        estimated = row&.[]("genero_estimado").to_s.strip.downcase
        case estimated
        when "masculino" then "MASCULINO"
        when "femenino"  then "FEMENINO"
        else nil
        end
      rescue
        nil
      end

      def normalize_es(str)
        s = ActiveSupport::Inflector.transliterate(str.to_s).downcase
        s.gsub(/[^a-z0-9\s]/, " ").squeeze(" ").strip
      end

      def reciprocal_link_type(type)
        map = {
          "Padre" => "Hijo","Hijo" => "Padre",
          "Abuelo" => "Nieto","Nieto" => "Abuelo",
          "Tio" => "Sobrino","Sobrino" => "Tio",
          "Padrino" => "Ahijado","Ahijado" => "Padrino",
          "Abogado" => "Defendido","Defendido" => "Abogado",
          "Jefe" => "Colaborador","Colaborador" => "Jefe",
          "Suegro" => "Yerno", "Yerno" => "Suegro"
        }
        map[type] || type
      end

      def members_similar?(member1, member2)
        fn1 = I18n.transliterate(member1.firstname.to_s.downcase)
        ln1a = I18n.transliterate(member1.lastname1.to_s.downcase)
        ln1b = I18n.transliterate(member1.lastname2.to_s.downcase)

        fn2 = I18n.transliterate(member2.firstname.to_s.downcase)
        ln2a = I18n.transliterate(member2.lastname1.to_s.downcase)
        ln2b = I18n.transliterate(member2.lastname2.to_s.downcase)

        firstname_match = fn1.include?(fn2) || fn2.include?(fn1)
        lastname1_match = ln1a.include?(ln2a) || ln2a.include?(ln1a)
        lastname2_match = ln1b.include?(ln2b) || ln2b.include?(ln1b)

        firstname_match && lastname1_match && lastname2_match
      end
    end
  end
end

