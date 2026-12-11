module VictimsHelper

	def gender_keys
		keys = [
			{:name=>"Femenino", :color=>"#EF4E50"},
			{:name=>"Masculino", :color=>"#80CBCB"},
			{:name=>"Sin definir", :color=>'#E0E0E0'}
		]
		return keys	
	end

	def age_keys
		keys = [
			{:name=>"50 +", :range=>[50,100000]},
			{:name=>"40s", :range=>[40,49]},
			{:name=>"30s", :range=>[30,39]},
			{:name=>"20s", :range=>[20,29]},
			{:name=>"< 20", :range=>[0,19]}
		]
	end

	def police_keys
		keys = [
			{:name=>"SEDENA", :categories=>["Militar SEDENA"]},
			{:name=>"PF/GN", :categories=>["Guardia Nacional", "Policía Federal"]},
			{:name=>"Policía Estatal", :categories=>["Policía Estatal (caminos)", "Policía Estatal (investigación)", "Policía Estatal (procesal)", "Policía Estatal (reacción)", "Policía Estatal (auxiliar)", "Policía Estatal (custodio penitenciario)", "Policía Estatal (bancaria)", "Policía Estatal (no especificado)"]},
			{:name=>"Policía Municipal", :categories=>["Policía Municipal (preventivo)","Policía Municipal (tránsito o vial)","Policía Municipal (comunitario)","Policía Municipal (no especificado)"]},
			{:name=>"Policía (no especificado)", :categories=>["Policía No Especificado u otro"]},
		]
		return keys
	end

    def law_enforcement_keys
        keys = [
            {:name=>"SEDENA", :categories=>"Militar SEDENA"},
            # {:name=>"SEMAR", :categories=>["Militar SEMAR"]},
            {:name=>"PF/GN", :categories=>"Guardia Nacional"},
            {:name=>"Policía Estatal", :categories=>"Policía Estatal (caminos)"},
            {:name=>"Policía Municipal", :categories=>"Policía Municipal (preventivo)"},
            {:name=>"Policía (no especificado)", :categories=>"Policía No Especificado u otro"},
            # {:name=>"FGR/Fiscalía Estatal", :categories=>[]}
        ]
        return keys
    end

    def female_victims(quarter, place, localVictims)
        quarterVictims = quarter.victims
        femaleQuarterVictims = localVictims.merge(quarterVictims).where(:gender=>"FEMENINO").length
        previousYear = previousYearQuarters(quarter)
        femaleYearVictims = femaleQuarterVictims
        previousYear.each{|q|
            quarterVictims = q.victims
            thisQuarteFemaleVictims = localVictims.merge(quarterVictims).where(:gender=>"FEMENINO").length
            femaleYearVictims += thisQuarteFemaleVictims
        }
        femaleViolence = false
        if (femaleQuarterVictims/place.population.to_f)*100000 > 1
            femaleViolence = true 
        elsif (femaleYearVictims/place.population.to_f)*100000 > 7
            femaleViolence = true                     
        end
        return femaleViolence
    end

    def passenger_killings(quarter, place)
    	passengerQuarterKillings = quarter.killings.merge(place.killings).where(:type_of_place=>typeOfPlaces[3][:typeArr]).length
    	previousYear = previousYearQuarters(quarter)
    	passengerYearKillings = passengerQuarterKillings
        previousYear.each{|q|
            quarterKillings = q.killings
            thisQuartePassengerKillings = q.killings.merge(place.killings).where(:type_of_place=>typeOfPlaces[3][:typeArr]).length
            passengerYearKillings += thisQuartePassengerKillings
        }
    	passengerViolence = false
    	if passengerQuarterKillings > 0 || passengerYearKillings > 1
    		passengerViolence = true
    	end
    	return passengerViolence
    end

    def commercial_killings(quarter, place)
    	commercialQuarterKillings = quarter.killings.merge(place.killings).where(:type_of_place=>typeOfPlaces[2][:typeArr]).length
    	previousYear = previousYearQuarters(quarter)
    	commercialYearKillings = commercialQuarterKillings
        previousYear.each{|q|
            quarterKillings = q.killings
            thisQuarteCommercialKillings = q.killings.merge(place.killings).where(:type_of_place=>typeOfPlaces[2][:typeArr]).length
            commercialYearKillings += thisQuarteCommercialKillings
        }
    	commercialViolence = false
    	if (commercialQuarterKillings/place.population.to_f)*200000 > 0 || (commercialYearKillings/place.population.to_f)*200000 > 3
    		commercialViolence = true
    	end
    	return commercialViolence
    end

    def police_victims(quarter, place, localVictims)
        policeQuarterVictims = localVictims.merge(quarter.victims).where.not(:legacy_role_officer=>[nil, "Civil deliberadamente ejecutado", "Civil aparentemente involucrado con el crimen organizado", "Civil accidentalmente ejecutado", "Civil no especificado", "Interno penitenciario", "No especificado"]).length
        previousYear = previousYearQuarters(quarter)
        policeYearVictims = policeQuarterVictims
        previousYear.each{|q|
            quarterVictims = q.victims
            thisQuartePoliceVictims = q.victims.merge(place.victims).where.not(:legacy_role_officer=>[nil, "Civil deliberadamente ejecutado", "Civil aparentemente involucrado con el crimen organizado", "Civil accidentalmente ejecutado", "Civil no especificado", "Interno penitenciario", "No especificado"]).length
            policeYearVictims += thisQuartePoliceVictims
        }
        policeViolence = false
        if policeQuarterVictims/place.population.to_f*10000 > 0.01 || policeYearVictims/place.population.to_f*10000 > 0.04
            policeViolence = true
        end
        return policeViolence    
    end

    def typeOfPlaces
    	myArr = [
			{:string=>"Vía pública", :typeArr=>["Vía pública (calle, avenida, banqueta, carretera)","Transporte privado (automóvil, motocicleta, bicileta)"], :color=>"#3EBF3E"},
			{:string=>"Inmueble habitacional", :typeArr=>["Inmueble habitacional propiedad del ejecutado (dentro o fuera)","Inmueble habitacional privado"], :color=>"#2F8F8F"},
			{:string=>"Comercio", :typeArr=>["Local comercial (taller, tiendita, farmacia, tortillería)","Inmueble comercial (centro comercial, gasolinera, hotel, bar)"], :color=>"#EF4E50"},
			{:string=>"Transporte de pasajeros", :typeArr=>["Transporte público colectivo (autobús, metro, tren)","Transporte público privado (taxi, UBER, mototaxi)"], :color=>"#EF974E"}			
		]
    	return myArr
    end

    def type_of_place_keys
        myArr = [
            {:string=>"Vía pública", :typeArr=>"Vía pública (calle, avenida, banqueta, carretera)", :color=>"#3EBF3E"},
            {:string=>"Inmueble habitacional", :typeArr=>"Inmueble habitacional propiedad del ejecutado (dentro o fuera)", :color=>"#2F8F8F"},
            {:string=>"Comercio", :typeArr=>"Local comercial (taller, tiendita, farmacia, tortillería)", :color=>"#EF4E50"},
            {:string=>"Transporte de pasajeros", :typeArr=>"Transporte público colectivo (autobús, metro, tren)", :color=>"#EF974E"}          
        ]
        return myArr
    end

    # Etiquetas fijas del módulo de víctimas que vienen del código (no de la base).
    # Si un texto no está en el mapa, se muestra tal cual.
    VICTIM_LABEL_KEYS = {
        "Nacional" => "victims.labels.national",
        "Estado" => "victims.labels.state",
        "Total" => "victims.labels.total",
        "TOTAL" => "victims.labels.total_upper",
        "Otros*" => "victims.labels.others_asterisk",
        "Otros" => "victims.labels.others",
        "Otro" => "victims.labels.other",
        "ESTADO" => "victims.labels.headers.state",
        "Z METRO" => "victims.labels.headers.metro_zone",
        "MUNICIPIO" => "victims.labels.headers.municipality",
        "GÉNERO" => "victims.labels.headers.gender",
        "Femenino" => "victims.labels.female",
        "Masculino" => "victims.labels.male",
        "No identificado" => "victims.labels.not_identified",
        "Sin definir" => "victims.labels.undefined",
        "Policía Estatal" => "victims.labels.state_police",
        "Policía Municipal" => "victims.labels.municipal_police",
        "Policía (no especificado)" => "victims.labels.police_unspecified",
        "Vía pública" => "victims.labels.public_road",
        "Inmueble habitacional" => "victims.labels.residence",
        "Comercio" => "victims.labels.commerce",
        "Transporte de pasajeros" => "victims.labels.passenger_transport",
        "ORGANIZACIÓN" => "shared.table_labels.organization",
        "POSICIÓN" => "shared.table_labels.role",
        "Otro/Sin definir" => "shared.table_labels.other_undefined",
    }.freeze

    def victim_label(text)
        key = VICTIM_LABEL_KEYS[text.to_s]
        key ? t(key) : text
    end

end
