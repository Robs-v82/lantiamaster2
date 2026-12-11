module StatesHelper
	def stateCriminalConflict(state)	
		myFloat = 0.0
		state.counties.where.not(:name=>"Sin definir").each{|county|
			unless county.population.nil?
				conflictScore = 0.0
				county.rackets.each{|racket|
					racket.rivals.each{|x|
						rival = Organization.find(x)
						if county.rackets.include? rival
							conflictScore += 0.25
						end
					}
				}
				if conflictScore > 1.0
					conflictScore = 1.0
				end
				countyPop = county.population
				statePop = state.population
				share = countyPop/statePop.to_f
				addition = share*conflictScore
				myFloat += addition
			end
		}
		return myFloat
	end

	def demo_states
		stateArr = ["Campeche", "Durango", "Morelos", "Sonora"]
		demoStates = State.where(:name=>stateArr)
		return demoStates
	end

	# Textos fijos de IRCO/ICON que llegan desde el controlador (no se cambian los valores guardados)
	INDEX_LABEL_KEYS = {
		"Crítico" => "states.index.labels.critical",
		"Alto" => "states.index.labels.high",
		"Medio" => "states.index.labels.medium",
		"Bajo" => "states.index.labels.low",
		"Mejora" => "states.index.labels.improvement",
		"Estable" => "states.index.labels.stable",
		"Deterioro" => "states.index.labels.deterioration",
		"Primer trimestre" => "states.index.labels.q1",
		"Segundo trimestre" => "states.index.labels.q2",
		"Tercer trimestre" => "states.index.labels.q3",
		"Cuarto trimestre" => "states.index.labels.q4",
		"ESTADO" => "states.index.labels.header_state",
		"POSICIÓN" => "states.index.labels.header_rank",
		"PUNTAJE" => "states.index.labels.header_score",
		"TENDENCIA" => "states.index.labels.header_trend",
		"MUNICIPIO" => "states.index.labels.header_municipality",
		"Índice de Riesgo por Crimen Organizado" => "states.index.labels.irco_index",
		"Índice de Conflictividad" => "states.index.labels.icon_index",
		"estado" => "states.index.labels.noun_state",
		"riesgo" => "states.index.labels.noun_risk",
		"conflictividad" => "states.index.labels.noun_conflict",
		"Conflictividad social" => "states.index.components.social_conflict",
		"Ingobernabilidad" => "states.index.components.ungovernability",
		"Violencia con daños colaterales" => "states.index.components.collateral_violence",
		"Violencia con impacto social" => "states.index.components.social_impact_violence",
		"Incluye movilizaciones sociales, marchas o manifestaciones, el surgimiento de grupos armados, y huelgas con impacto mediático" => "states.index.definitions.social_conflict",
		"Incluye linchamientos, fugas o motines en centros de readaptación social, bloqueos en vías de comunicación, retenes en carreteras o toma de instalaciones" => "states.index.definitions.ungovernability",
		"Incluye rafagueos, balaceras, incendios provocados y robo en carreteras" => "states.index.definitions.collateral_violence",
		"Incluye atentados, agresiones o secuestros de figuras públicas, así como casos de trata de personas" => "states.index.definitions.social_impact_violence",
		"Violencia generalizada" => "states.index.warnings.widespread",
		"Agresiones a mujeres" => "states.index.warnings.women",
		"Agresiones a comercios" => "states.index.warnings.businesses",
		"Agresiones a autoridades" => "states.index.warnings.authorities",
		"Agresiones en el transporte de pasajeros (IRCO municipal)" => "states.index.warnings.transport",
	}.freeze

	def index_label(text)
		key = INDEX_LABEL_KEYS[text.to_s]
		return t(key) if key
		quarter = text.to_s.match(/\AT([1-4])\z/)
		return "#{t('states.index.quarter_prefix')}#{quarter[1]}" if quarter
		text
	end

	# Sufijo de posición: en español se mantiene la lógica original (er para 1 y 3, o para el resto)
	def index_ordinal(rank)
		n = rank.to_i
		if I18n.locale == :en
			return "th" if [11, 12, 13].include?(n % 100)
			{ 1 => "st", 2 => "nd", 3 => "rd" }.fetch(n % 10, "th")
		else
			(n == 1 || n == 3) ? "er" : "o"
		end
	end

end
