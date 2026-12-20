module DatasetsHelper

	def designated_ancestor_for(org)
		current = org&.parent
		while current.present?
		  return current if current.designation
		  current = current.parent
		end
		nil
	end

	# Valida que el hit tenga plain_text y que el apellido paterno del member aparezca en él.
	# Normaliza mayúsculas/minúsculas y acentos antes de comparar.
	def hit_text_matches_member?(hit, member)
		return false if member.nil? || hit.plain_text.blank? || member.lastname1.blank?
		normalize_for_match(hit.plain_text).include?(normalize_for_match(member.lastname1))
	end

	def normalize_for_match(str)
		str.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase.squish
	end

	ACCENT_CLASSES = { "a" => "aáàäâAÁÀÄÂ", "e" => "eéèëêEÉÈËÊ", "i" => "iíìïîIÍÌÏÎ", "o" => "oóòöôOÓÒÖÔ", "u" => "uúùüuÚÙÜÛ", "n" => "nñNÑ" }.freeze

	# Resalta en amarillo (mismo estilo de docs/compliance) el nombre y apellidos del member dentro del texto.
	# Si aparecen varias palabras seguidas del nombre, el espacio entre ellas también se resalta.
	# Ignora mayúsculas y acentos. Palabras de menos de 3 letras no se resaltan por sí solas.
	def highlight_member_names(text, member)
		escaped = ERB::Util.html_escape(text.to_s)
		words = [member.firstname, member.lastname1, member.lastname2].flat_map { |f| f.to_s.strip.split(/\s+/) }.reject { |w| w.length < 3 }
		return escaped if words.empty?
		sequences = []
		(0...words.length).each { |i| (i...words.length).each { |j| sequences << words[i..j] } }
		alternatives = sequences.sort_by { |seq| -seq.join(" ").length }.map { |seq| seq.map { |w| member_name_pattern(w) }.join('\s+') }
		pattern = Regexp.new("(?<!\\p{L})(" + alternatives.join("|") + ")(?!\\p{L})", Regexp::IGNORECASE)
		escaped.gsub(pattern) { %(<span style="background-color: #ffee58;">#{$1}</span>) }.html_safe
	end

	def member_name_pattern(token)
		token.split(/\s+/).map { |word|
			word.chars.map { |c|
				base = c.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase
				if ACCENT_CLASSES[base]
					"[#{ACCENT_CLASSES[base]}]"
				else
					Regexp.escape(c)
				end
			}.join
		}.join('\s+')
	end

	# Mes y año del briefing en el idioma activo (ej. "enero de 2026" / "January 2026")
	def briefing_month_label(briefing)
		return nil if briefing.month_number.blank? || briefing.year.blank?
		I18n.l(Date.new(briefing.year.to_i, briefing.month_number.to_i, 1), format: :month_year)
	end

	# Nivel de suscripción en el idioma activo (A-F se mantienen igual)
	def subscription_level_label(level)
		case level
		when "sin suscripción" then I18n.t('members_search.levels.none')
		when "prueba" then I18n.t('members_search.levels.trial')
		when "pruebas" then I18n.t('members_search.levels.trials')
		when "ilimitada" then I18n.t('members_search.levels.unlimited')
		else level
		end
	end

	# Textos de la ficha de resultados (solo presentación; los valores guardados no cambian)
	OUTCOME_LABEL_KEYS = {
		"Persona señalada" => "members_outcome.labels.flagged",
		"Persona expuesta" => "members_outcome.labels.exposed",
		"Líder" => "members_outcome.labels.leader",
		"Miembro" => "members_outcome.labels.member",
		"Socio" => "members_outcome.labels.partner",
		"Autoridad vinculada" => "members_outcome.labels.authority_linked",
		"Servicios lícitos" => "members_outcome.labels.lawful_services",
		"Familiar/allegado" => "members_outcome.labels.relative",
		"Autoridad expuesta" => "members_outcome.labels.authority_exposed",
		"Masculino" => "members_outcome.labels.male",
		"Femenino" => "members_outcome.labels.female",
		"Sin especificar" => "members_outcome.labels.unspecified",
		"Sin definir" => "members_outcome.labels.undefined",
	}.freeze

	# Vínculos entre members: el texto guardado está en español (masculino y femenino); en inglés se traduce con members_outcome.link_types
	LINK_TYPE_KEYS = {
		"Padre" => "father", "Madre" => "mother",
		"Hijo" => "son", "Hija" => "daughter",
		"Abuelo" => "grandfather", "Abuela" => "grandmother",
		"Nieto" => "grandson", "Nieta" => "granddaughter",
		"Tio" => "uncle", "Tia" => "aunt",
		"Sobrino" => "nephew", "Sobrina" => "niece",
		"Primo" => "cousin", "Prima" => "cousin",
		"Hermano" => "brother", "Hermana" => "sister",
		"Esposo" => "husband", "Esposa" => "wife",
		"Conyuge" => "spouse", "Pareja" => "partner",
		"Socio" => "partner", "Socia" => "partner",
		"Suegro" => "father_in_law", "Suegra" => "mother_in_law",
		"Yerno" => "son_in_law", "Nuera" => "daughter_in_law",
		"Cuñado" => "brother_in_law", "Cuñada" => "sister_in_law",
		"Padrino" => "godfather", "Madrina" => "godmother",
		"Ahijado" => "godson", "Ahijada" => "goddaughter",
		"Compadre" => "compadre", "Comadre" => "comadre",
		"Abogado" => "lawyer", "Abogada" => "lawyer",
		"Defendido" => "client", "Defendida" => "client",
		"Jefe" => "boss", "Jefa" => "boss",
		"Colaborador" => "collaborator", "Colaboradora" => "collaborator",
		"Asociado" => "associate", "Asociada" => "associate",
		"Allegado" => "close_associate", "Allegada" => "close_associate",
		"Compañero" => "companion", "Compañera" => "companion",
		"Enlace" => "liaison",
		"Amigo" => "friend", "Amiga" => "friend",
	}.freeze

	# Texto de la fila "Designación del Departamento de Estado" (datos de MembersOutcomeData.state_designation)
	def state_designation_html(d)
		return t('members_outcome.not_linked_designated') unless d[:status] == "designated"

		date = d[:date]&.strftime("%d/%m/%Y")
		terrorist = content_tag(:span, t('members_outcome.designated_terrorist'), class: "marked-text")

		if d[:source] == "self"
			safe_join([terrorist, tag.br, date])
		else
			tipo = d[:relation] == "subordinate_to" ? t('members_outcome.relation.subordinate_to') : t('members_outcome.relation.allied_to')
			safe_join([
				t('members_outcome.linked_org', type: tipo, name: d[:name]), tag.br,
				terrorist, tag.br,
				content_tag(:span, date, style: "padding: 2px 4px !important;")
			])
		end
	end

	def link_label(text)
		key = LINK_TYPE_KEYS[text.to_s.strip]
		return text unless key && I18n.locale == :en
		t("members_outcome.link_types.#{key}")
	end

	def outcome_label(text)
		key = OUTCOME_LABEL_KEYS[text.to_s]
		key ? t(key) : text
	end

end
