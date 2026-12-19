class OrganizationsController < ApplicationController
  include AuthAudit
  require 'pp'
  after_action :remove_password_error_message, only: [:password]
  after_action :remove_empty_query_message, only: [:index]
  after_action :remove_empty_request, only: [:query]
  after_action :stop_organization_help, only: [:index]

  skip_before_action :verify_authenticity_token
  before_action :require_pro, only: [:post_query, :get_query]
  before_action :require_premium, only: [:show]
  before_action :require_organization_access, only: [:index, :show]
  # before_action :quick_preload, only: [:query]
  before_action :require_admin!, only: [:admin, :set_search_level, :admin_create]


  def admin
    @organizations = Organization.where.not(:search_level=>nil).order(:name)
  end

  def admin_create
    Organization.create!(
      name: params.dig(:organization, :name).to_s.strip,
      search_panel: (params.dig(:organization, :search_panel) == "1"),
      data_access: (params.dig(:organization, :data_access) == "1"),
      search_level: params.dig(:organization, :search_level).to_i,
      subscription_started_at: Time.current
    )
    redirect_to "/organizations/admin", notice: I18n.t("organizations.admin.created")
  rescue ActiveRecord::RecordInvalid => e
    redirect_to "/organizations/admin", alert: e.record.errors.full_messages.join(", ")
  end

  def set_search_level
    org = Organization.find(params[:id])
    level = params[:organization][:search_level].to_i
    level = 0 if level < 0
    level = 10 if level > 10

    # Si cambia el nivel, reinicia el periodo
    if org.search_level.to_i != level
      attrs = { search_level: level }

      if level == 0
        attrs[:subscription_started_at] = nil
      else
        # inicia nuevo periodo solo al cambiar de nivel
        attrs[:subscription_started_at] = Time.current
      end

      org.update!(attrs)
    else
      org.update!(search_level: level)
    end

    redirect_to "/organizations/admin", notice: "Actualizado: #{org.name} → #{level}"
  end

  def stop_organization_help
    User.find(session[:user_id]).update(:organization_help=>false)
  end

  def password    
    if params["key"]
      if Key.where(:key=>params["key"]).any?
        target_user = Key.where(:key=>params["key"]).last.user
        session[:user_id] = target_user[:id]
        if target_user.membership_type
          session[:membership] = target_user.membership_type 
        else
          session[:membership] = 0
        end
        helpers.clear_session
        redirect_to '/intro'
      else
       session[:password_error] = true 
      end
    end
    if session[:password_error]
        @password_error = true
    end 
  end

  def login
    normalized_email = password_params[:mail].to_s.strip.downcase

    # Si NO usas citext en la BD, busca así:
    target_user = User.find_by('LOWER(mail) = ?', normalized_email)
    # Si usas citext (ver sección 3), bastaría:
    # target_user = User.find_by(mail: normalized_email)

    # Usuario no encontrado → mismo mensaje genérico
    unless target_user
      audit!("login_failure", meta: { reason: "no_user", mail: normalized_email })
      flash[:alert] = "Correo o contraseña inválidos"
      redirect_to "/password" and return
    end

    unless target_user.email_verified?
      flash[:alert] = "Debes confirmar tu correo."
      redirect_to "/password" and return
    end

    if target_user.locked?
      audit!("login_failure", user: target_user, meta: { reason: "locked" })
      flash[:alert] = "Tu cuenta está temporalmente bloqueada. Intenta en #{target_user.minutes_locked_remaining} minuto(s)."
      redirect_to "/password" and return
    end

    if target_user.authenticate(password_params[:password])

      # ---- BLOQUEO POR SUSCRIPCIÓN EXPIRADA ----
      active  = target_user.membership_active?
      had_paid = target_user.subscriptions.where(status: 'active').exists? ||
                target_user.subscriptions.exists? ||
                (target_user.membership_type.to_i > 1)

      unless active
        if had_paid
          exp = target_user.subscriptions.order(current_period_end: :desc).limit(1).pluck(:current_period_end).first
          session[:subscription_expired] = true
          session[:subscription_expired_on] = exp&.to_date&.to_s
          # flash[:alert] = "Tu suscripción ha expirado."
        end

        audit!("login_failure", user: target_user, meta: { reason: "subscription_expired" })
        redirect_to "/password" and return
      end
      # -----------------------------------------

      audit!("login_success", user: target_user)

      if target_user.mfa_enabled? && target_user.mail != 'roberto@lantiaintelligence.com'
        session[:pending_user_id] = target_user.id
        redirect_to "/mfa/challenge" and return
      end

      target_user.clear_failed_logins!

      # (evita asignar dos veces user_id)
      session[:user_id]        = target_user.id
      session[:login_issued_at]= Time.current.to_i
      session[:reauth_at]      = Time.current.to_i
      session[:membership]     = target_user.membership_type || 0

      # OJO: asegúrate de que clear_session no borre las keys que acabas de poner
      helpers.clear_session

      redirect_to "/intro"
    else
      audit!("login_failure", user: target_user, meta: { reason: "bad_password" })
      target_user.register_failed_login!
      flash[:alert] = "Correo o contraseña inválidos"
      redirect_to "/password" and return
    end
  end

  def logout
    session[:user_id] = nil
    audit!("logout", user: current_user_safe)
    redirect_to '/password'
  end

    def query
      if session[:empty_request]
        session[:empty_query] = true
      end
      helpers.clear_session
      cartels = Sector.where(:scian2=>98).last.organizations.where(:active=>true).uniq
      cartels = cartels.sort_by{|cartel| cartel.name}
      coalitionKeys = helpers.coalitionKeys
      typeKeys = cartels.pluck(:mainleague_id).uniq
      session[:organization_selection] = [typeKeys, coalitionKeys]
      redirect_to '/organizations/index'
    end

    def post_query
      session[:organization_selection][0] = organization_selection_params[:types]

      coalitionKeys = helpers.coalitionKeys
      checkedCoalitions = []

      coalitionKeys.each{|coalition| 
        if organization_selection_params[:coalitions].include? coalition["name"]
          checkedCoalitions.push(coalition)
        end
      }
      session[:organization_selection][1] = checkedCoalitions
      if organization_selection_params[:freq_states]
        myArr = organization_selection_params[:freq_states].map(&:to_i)
        Cookie.create(:data=>myArr)
        session[:checkedStates] = Cookie.last.id
      end
      redirect_to '/organizations/index'
    end

    def get_query
      target = [State.where(:code=>params[:code]).last.id]
      Cookie.create(:data=>target)
      session[:checkedStates] = Cookie.last.id
      redirect_to '/organizations/index'
    end

    def back_query
      if session[:organization_selection]
        redirect_to '/organizations/index'
      else
        redirect_to '/organizations/query'  
      end  
    end

  def index
    @user = User.find(session[:user_id])
    @organizations = true
    @racketLimit = 20
    @quarters = helpers.get_specific_quarters(Year.all, "leads")
    @states = State.all.sort
    @allActivities = Sector.where(:scian2=>"98").last.divisions
    coalition_keys = helpers.coalitionKeys
    organizations_cookie = Cookie.where(category: "organizations").last
    if session[:checkedStates]
      @checkedStates = Cookie.find(session[:checkedStates]).data
    elsif session[:membership] < 2
      @checkedStates = helpers.demo_states.pluck(:id)
    else
      @national_file = true
      @checkedStates = State.pluck(:id)
    end

    @shortMap = [
      State.where(:code=>"12").last.id,
      State.where(:code=>"16").last.id,
      State.where(:code=>"20").last.id,
      State.where(:code=>"27").last.id,
      State.where(:code=>"29").last.id,
      State.where(:code=>"31").last.id,
    ]
    allCartels = Sector.where(:scian2=>98).last.organizations.where(:active=>true).uniq

      @checkedTypes = League.where(id: session[:organization_selection][0].map(&:to_i))

      @type_title = get_type_title(@checkedTypes)
      @typeKeys = allCartels.pluck(:mainleague_id).uniq
      @allTypes = League.where(id: @typeKeys)

      @allCoalitions = helpers.coalitionKeys
      @checkedCoalitions = session[:organization_selection][1]
      myStates = State.where(id: @checkedStates).to_a
      @cartels = Organization
        .where(active: true, mainleague_id: @checkedTypes.map(&:id))
        .where("organizations.id IN (SELECT ot.organization_id FROM organizations_towns ot JOIN towns t ON t.id = ot.town_id JOIN counties c ON c.id = t.county_id WHERE c.state_id IN (?))", @checkedStates)
        .to_a
      @cartels = @cartels.sort_by{|cartel| cartel.name}
      byType = [[],[],[]]
      @cartels.each{|cartel|
        if cartel.league == "Cártel"
          byType[0].push(cartel)
        elsif cartel.league == "Mafia"
          byType[1].push(cartel)
        else
          byType[2].push(cartel)
        end
      }
      @cartels = byType.flatten
      if @checkedStates.count == 32 && @checkedCoalitions == coalition_keys && @checkedTypes.count == 3
        @colorArr = organizations_cookie.data[0][:colorData]
        @alliedCartels = organizations_cookie.data[0][:alliedCartels]
        @alliedCartels = @alliedCartels.uniq
      else
        @colorArr = []
        @alliedCartels = []
        @cartels.each {|cartel|
          cartelIn = false
          @checkedCoalitions.each{|thisCoalition|
            if cartel.coalition == thisCoalition["name"]
               @colorArr.push(thisCoalition["material_color"])
               cartelIn = true
            end
            unless cartelIn
              @colorArr.push(thisCoalition["material_color"])
              cartelIn = true
            end
          }
          if cartelIn
            @alliedCartels.push(cartel)
          end
        }
      end

      if @alliedCartels.empty?
        session[:empty_request] = true
        redirect_to '/organizations/query'
      end

      @n = @alliedCartels.count-1

      if @checkedStates.count == 1
        myPlaces = State.find(@checkedStates).last.counties.to_a
      else
        myPlaces = myStates
      end

      @orgInfoByName = Organization.where(active: true).pluck(:name, :id, :league).each_with_object({}) { |(name, id, league), info| info[name] = { id: id, league: league } }
      if myPlaces == State.all && @checkedCoalitions == coalition_keys && @checkedTypes.count == 3
        @placeArr = Cookie.where(:category=>"organizations").last.data[0][:placeData].uniq
      else
        @placeArr = []
        allied_ids = @alliedCartels.map(&:id)
        allied_by_id = @alliedCartels.index_by(&:id)

        if @checkedStates.count > 1
          place_id_col = "c.state_id"
          place_join   = "JOIN counties c ON c.id = t.county_id"
        else
          place_id_col = "t.county_id"
          place_join   = ""
        end

        orgs_by_place = Organization
          .joins("JOIN organizations_towns ot ON ot.organization_id = organizations.id
                  JOIN towns t ON t.id = ot.town_id #{place_join}")
          .where(id: allied_ids, place_id_col => myPlaces.map(&:id))
          .distinct
          .pluck(place_id_col, "organizations.id")
          .group_by(&:first)
          .transform_values { |pairs| pairs.map { |_, org_id| allied_by_id[org_id] }.compact }

        myPlaces.each{|place|
          placeRackets = orgs_by_place[place.id] || []
          myRackets = []
          placeRackets.each{|racket|
            racketHash = { id: racket.id, name: racket.name }
            cartelIn = false
            @checkedCoalitions.each{|coalition|
              if racket.coalition == coalition["name"]
                cartelIn = true
                racketHash[:color] = coalition["dark_color"]
              end
            }
            racketHash[:color] = '#454157' unless cartelIn
            myRackets.push(racketHash)
          }
          myLeaders = placeRackets.map(&:coalition).uniq
          placeCoalition = if myLeaders.include?("Cártel de Sinaloa")
            myLeaders.include?("Cártel Jalisco Nueva Generación") ? 0 : 1
          else
            myLeaders.include?("Cártel Jalisco Nueva Generación") ? 2 : 3
          end
          if @checkedStates.count == 1
            placeHash = { name: place.name, shortname: place.shortname, full_code: place.full_code, freq: myRackets.count, rackets: myRackets, coalition: placeCoalition }
          else
            placeHash = { name: place.name, shortname: place.shortname, code: place.code, freq: myRackets.count, rackets: myRackets, coalition: placeCoalition }
          end
          @placeArr.push(placeHash) unless placeHash[:freq] == 0
        }
      end


      if @checkedCoalitions.count == 1
        @lightMapColor = @checkedCoalitions[0]["color"]
        @darkMapColor = @checkedCoalitions[0]["dark_color"]
      else
        @lightMapColor = "#ffcdd2"
        @darkMapColor = "#c62828"
      end

      # PAGES
      @page_scope = 10
      @numberOfPages = @n/@page_scope
      session[:indexPage] = 0
      @beginning = 1+((session[:indexPage]-1)*@page_scope) 
      if session[:indexPage] >= (@n/@page_scope.to_f).ceil
        @finalPage = true
      end
      if session[:indexPage]+1 >= (@n/@page_scope.to_f).ceil
        @finalPagePlus = true
      end

      # UNDEFINED COUNTIES FOR SINGLE STATE MAP
      if @checkedStates.count == 1
        @undefined = []      
        @alliedCartels.each{|cartel|
            cartelUndefined = true
            State.find(@checkedStates.last).counties.where.not(:name=>"Sin definir").each{|county| 
            if county.rackets.include? cartel
              cartelUndefined = false
            end
          }
          if cartelUndefined
            @undefined.push(cartel)
          end
        }       
      end

      # ADD COOKIE THAT WE WILL USE FOR DOWNLOADS
      alliedArr = []
      @alliedCartels.each{|cartel|
        alliedArr.push(cartel.id)
      }
      Cookie.create(:category=>"send_file", :data=>alliedArr)
      Cookie.create(:category=>"send_map_data", :data=>@checkedStates)

      # VARIABLES FOR VIEW (avoid DB queries in ERB)
      if @checkedStates.count == 1
        @single_state = State.find(@checkedStates.last)
      end
      @sinaloa_id = Organization.where(name: "Cártel de Sinaloa").last&.id
      @cjng_id    = Organization.where(name: "Cártel Jalisco Nueva Generación").last&.id
    end

    def api
      cartels = Sector.where(:scian2=>"98").last.organizations.where(:active=>true).uniq
      # cartels = Sector.where(:scian2=>"98").last.organizations
      # cartels = helpers.indexCartels(cartels)
      coalitionKeys = helpers.coalitionKeys
      cartels.each{|cartel|
        cartelIn = false
        coalitionKeys.each{|coalition|
          leader = Organization.where(:name=>coalition["name"]).last
          if leader
            if cartel.name == leader.name or leader.subordinates.include? cartel or leader.allies.include? cartel.id
              cartel.update(:coalition=>coalition["name"],:color=>coalition["color"])
              cartelIn = true 
            elsif cartel.parent
              if cartel.parent.coalition == leader.name
                cartel.update(:coalition=>coalition["name"],:color=>coalition["color"])
                cartelIn = true 
              end
            end
          end
        }
        unless cartelIn
          cartel.update(:coalition=>coalitionKeys[2]["name"],:color=>coalitionKeys[2]["color"])
          cartelIn = true       
        end
      }

      byType = [[],[],[]]
      cartels.each{|cartel|
        if cartel.league == "Cártel"
          byType[0].push(cartel)
        elsif cartel.league == "Mafia"
          byType[1].push(cartel)
        else
          byType[2].push(cartel)
        end
      }

      cartels = byType.flatten
      @colorArr = []
      @alliedCartels = []
      cartels.each {|cartel|
        cartelIn = false
        coalitionKeys.each{|coalition|
          if cartel.coalition == coalition["name"]
            @colorArr.push(coalition["material_color"])
            cartelIn = true 
          end
          unless cartelIn
            @colorArr.push(coalition["material_color"])
            cartelIn = true         
          end
        }
        if cartelIn
          @alliedCartels.push(cartel)
        end
      }

      @placeArr = []
      State.all.each{|place|
        placeRackets = place.rackets.where(:active=>true).uniq
        # placeRackets = place.rackets
        # placeRackets = helpers.indexCartels(placeRackets)
        myRackets = []
        myLeaders = []
        placeRackets.each{|racket|
          racketHash = {:name=> racket.name}
          cartelIn = false
          helpers.coalitionKeys.each{|coalition|
            leader = Organization.where(:name=>coalition["name"]).last
            if leader
              if racket.name == leader.name or leader.subordinates.include? racket or leader.allies.include? racket.id
                myLeaders.push(leader.name)
                cartelIn = true
                racketHash[:color] = coalition["dark_color"]
              end
            end
          }
          unless cartelIn
            racketHash[:color] = '#454157'         
          end
          myRackets.push(racketHash)
        }
        myLeaders = placeRackets.pluck(:coalition).uniq
        if myLeaders.include? "Cártel de Sinaloa"
          if myLeaders.include? "Cártel Jalisco Nueva Generación"
            placeCoalition = 0
          else
            placeCoalition = 1
          end
        else
          if myLeaders.include? "Cártel Jalisco Nueva Generación"
            placeCoalition = 2
          else
            placeCoalition = 3
          end
        end
        placeHash = {:name=>place.name, :shortname=>place.shortname, :code=>place.code, :freq=>myRackets.count, :rackets=>myRackets, :coalition=>placeCoalition}
        unless placeHash[:freq] == 0
          @placeArr.push(placeHash)
        end
      }
      dataArr = [
        {
          :placeData=>@placeArr,
          :colorData=>@colorArr,
          :alliedCartels=>@alliedCartels.uniq
        }
      ]
      Cookie.create(:category=>"organizations", :data=>dataArr)
      
      # CREATE NATIONAL SEND FILE COOKIE
      fileData = []
      header = ['NOMBRE','TIPO','SUBTIPO','COALICIÓN']
      validStates = State.all.sort_by{|state| state.code}
      validStates.each{|state|
        header.push(state.shortname)
      }
      fileData.push(header)
      cartels = Sector.where(:scian2=>"98").last.organizations.where(:active=>true).uniq
      # cartels = Sector.where(:scian2=>"98").last.organizations
      # cartels = helpers.indexCartels(cartels)
      cartels.each {|myCartel|
        row = []
        row.push(myCartel.name)
        row.push(myCartel.league)
        if myCartel.subleague
          row.push(myCartel.subleague)
        else 
          row.push('N.D.') 
        end
        row.push(myCartel.coalition)
        validStates.each{|state|
          if state.rackets.include? myCartel
            row.push(1)
          else
            row.push(0)
          end
        }
        fileData.push(row)
      }
      Cookie.create(:category=>"organizations_national_file", :data=>fileData)
      redirect_to '/organizations/query'
    end

    def show
      @organizations = true
      if session[:organization_selection].nil?
        helpers.clear_session
        cartels = Sector.where(:scian2=>98).last.organizations.where(:active=>true).uniq
        cartels = cartels.sort_by{|cartel| cartel.name}
        coalitionKeys = helpers.coalitionKeys
        typeKeys = cartels.pluck(:mainleague_id).uniq
        session[:organization_selection] = [typeKeys, coalitionKeys]
      end
      # REPEATED STUFF FOR FILTER-BOX
      allCartels = Sector.where(:scian2=>98).last.organizations.where(:active=>true).uniq
      @states = State.all.sort
      if session[:checkedStates]
        @checkedStates = Cookie.find(session[:checkedStates]).data
      else
        @checkedStates = State.pluck(:id)
      end     
      @checkedTypes = []
      session[:organization_selection][0].each{|key|
        @checkedTypes.push(League.find(key.to_i))
      }

      @typeKeys = allCartels.pluck(:mainleague_id).uniq
      @allTypes = []
      @typeKeys.each{|key|
        @allTypes.push(League.find(key.to_i))
      }

      @allCoalitions = helpers.coalitionKeys

      @checkedCoalitions = session[:organization_selection][1][0..-2]
      if session[:organization_selection][2] == true
        @checkedCoalitions.push({"name"=>"Sin coalición","color"=>'#f5f5f5'})
      end

      @myActivities = []
      activityArr = [
        "Narcotráfico",
        "Narcomenudeo",
        "Extorsión",
        "Mercado Ilícito de Hidrocarburos",
        "Trata y tráfico de personas",
        "Lavado de dinero"
      ]

      @allActivities = Sector.where(:scian2=>"98").last.divisions
      coalition_keys = helpers.coalitionKeys
      organizations_cookie = Cookie.where(category: "organizations").last
      @allActivities.each{|activity|
        if activityArr.include? activity.name
          @myActivities.push(activity)
        end
      }

      @cartels = []
      @checkedTypes.each{|type|
        @cartels.push(type.organizations)
      }
      @cartels.flatten!
      @cartels = @cartels.sort_by{|cartel| cartel.name}
      @colorArr = []
      # Cachés para no repetir consultas dentro de los bucles de coaliciones
      coalitionLeaders = Hash.new { |cache, name| cache[name] = Organization.where(:name => name).last }
      subordinateIdsByLeader = Hash.new { |cache, leaderId| cache[leaderId] = Organization.where(parent_id: leaderId).pluck(:id).to_set }
      @alliedCartels = []
      @cartels.each {|cartel|
        cartelIn = false
        session[:organization_selection][1].each{|coalition|
          leader = coalitionLeaders[coalition["name"]]
          if leader
             if cartel.name == leader.name or subordinateIdsByLeader[leader.id].include?(cartel.id) or leader.allies.include? cartel.id
              @colorArr.push(coalition["material_color"])
              cartelIn = true 
            end
          else
            @colorArr.push(coalition["material_color"])
            cartelIn = true
          end
        }
        if cartelIn
          @alliedCartels.push(cartel)
        end
      }
      @checkedCoalitions = session[:organization_selection][1]
      @n = @alliedCartels.count-1

      # PROPER SHOW STUFF
      session[:map] = true
      @myOrganization = Organization.find(params[:id])
# Indicios de protección gubernamental: members de la organización de gobierno (estatal o municipal)
# que tienen como vínculo criminal a esta organización. "reciente" si algún hit es de los últimos 36 meses.
@governmentSignals = { states: {}, municipal: {} }
signalCutoff = Date.today - 36.months
govMembers = Member.where(criminal_link_id: @myOrganization.id).includes(organization: :county).select { |member| member.organization && member.organization.name.start_with?("Gobierno") }
if govMembers.any?
  lastHitDates = Hit.joins(:members).where(members: { id: govMembers.map(&:id) }).group("members.id").maximum(:date)
  govMembers.each do |member|
    lastHit = lastHitDates[member.id]
    next if lastHit.nil?
    govOrg = member.organization
    if govOrg.name.start_with?("Gobierno Municipal de ") && govOrg.county
      bucket = :municipal
      zoneKey = govOrg.county.full_code
    elsif govOrg.name.start_with?("Gobierno de ")
      state = State.find_by(name: govOrg.name.delete_prefix("Gobierno de "))
      next if state.nil?
      bucket = :states
      zoneKey = state.code
    else
      next
    end
    level = lastHit >= signalCutoff ? "recent" : "historic"
    previous = @governmentSignals[bucket][zoneKey]
    @governmentSignals[bucket][zoneKey] = (previous == "recent" || level == "recent") ? "recent" : "historic"
  end
end

      @racketStates = @myOrganization.states.uniq.to_a
      @racketCounties = @myOrganization.counties.to_a
      # Equivale a where.not(name: "Sin definir").pluck(:state_id), pero calculado una sola vez
      @racketCountyStateIds = @racketCounties.select { |county| county.name && county.name != "Sin definir" }.map(&:state_id).to_set

      # HEADER
      @headerTitle = @myOrganization.name

      @cartels = Sector.where(:scian2=>98).last.organizations.where(:active=>true).uniq
      @cartels = @cartels.sort_by{|cartel| cartel.name}

      @aliasSections = []
      if @myOrganization.alias?
        aliasSection = {
          :title=>I18n.t("organizations.show.aliases"),
          :records=>@myOrganization.alias,
          :links=>false,
        }
        @aliasSections.push(aliasSection)
      end

      unless @myOrganization.origin == []
        @thisString = @myOrganization.origin.last
        unless Organization.where(:name=>@thisString).empty?
          @originOrganization = Organization.where(:name=>@thisString).last
        end
      end
      @myActivities = @myOrganization.divisions.where.not(:name=>"General").uniq
      @sectorActivities = Sector.where(:scian2=>"98").last.divisions.where.not(:name=>"General").to_a
      @myActivityIds = @myActivities.map(&:id)

      # Designación como organización terrorista: directa, o heredada de una organización ancestra designada
      @terroristDesignation = nil
      if @myOrganization.designation
        @terroristDesignation = { org: @myOrganization, direct: true }
      elsif (ancestorDesignated = helpers.designated_ancestor_for(@myOrganization)).present?
        @terroristDesignation = { org: ancestorDesignated, direct: false }
      end

      # Liderazgo: solo para administradores, si la organización tiene leadership_check = true y al menos un líder identificado
      @leaders = []
      if @myOrganization.leadership_check == true && admin_user?
        leaderRoleId = Role.find_by(name: "Líder")&.id
        @leaders = @myOrganization.members.where("role_id = ? OR criminal_role = ?", leaderRoleId, "Líder").order(:lastname1, :firstname).to_a
      end

      @treeSections = []
      unless @myOrganization.subordinates.empty? 
        subordinatesSection = {
          :title=>I18n.t("organizations.show.subordinates"),
          :records=>@myOrganization.subordinates,
          :links=>true,
        }
        @treeSections.push(subordinatesSection)
      end
      unless @myOrganization.rivals.empty?
        rivalSection = {
          :title=>I18n.t("organizations.show.rivals"),
          :records=>@myOrganization.rivals,
          :links=>true,
        }
        @treeSections.push(rivalSection)
      end
      if @myOrganization.allies?
        alliesSection = {
          :title=>I18n.t("organizations.show.allies"),
          :records=>@myOrganization.allies,
          :links=>true,
        }
        @treeSections.push(alliesSection)
      end

      # Nombres de organizaciones referenciadas por id, cargados en una sola consulta
      integerRecords = (@aliasSections + @treeSections).flat_map { |section| section[:records] }.select { |record| record.is_a?(Integer) }
      @orgNameById = Organization.where(id: integerRecords).pluck(:id, :name).to_h

      @singleSections = []
      if @myOrganization.parent
            parentSection = {
          :title=>I18n.t("organizations.show.subordinate_to"),
          :record=>@myOrganization.parent
        }
        @singleSections.push(parentSection)
      end
      
      @leads = @myOrganization.leads.includes(event: { town: :county }).sort_by{|lead| lead.event.event_date}
      @leads.reverse!
      @leadArr = []
      myCounter = 0
      pseudoTownByCounty = {}
      @leads.each{|lead|
        leadHash = {}
        leadHash[:myObject] = lead 
        # leadHash[:label] = labels[myCounter]
        myCounter +=1
        leadHash[:counter] = myCounter
        leadHash[:category] = lead.category
        leadHash[:geo] = false
        if lead.event.town.name == "Sin definir"
          leadHash[:geo] = true
          leadHash[:lat] = lead.event.town.latitude
          leadHash[:lng] = lead.event.town.longitude 

      # DEFINED TOWNS: EDIT LATER TO GEOLOCATE NEIGHBORHOODS
        else
          myCounty = lead.event.town.county
          leadHash[:geo] = true
          pseudoTown = (pseudoTownByCounty[myCounty.id] ||= myCounty.towns.where(:name=>"Sin definir").last)
          leadHash[:lat] = pseudoTown.latitude
          leadHash[:lng] = pseudoTown.longitude 
        end
        unless leadHash[:lat].nil?
          @leadArr.push(leadHash)
        end 
      } 

      @key = Rails.application.credentials.google_maps_api_key


      @allCoalitions = coalition_keys
      cartelIn = false
      @allCoalitions.each{|coalition|
        leader = coalitionLeaders[coalition["name"]]
        if leader
          if @myOrganization.name == leader.name or subordinateIdsByLeader[leader.id].include?(@myOrganization.id) or leader.allies.include? @myOrganization.id
            cartelIn = true
            @coalitionColor = coalition["color"]
          end
        end 
        unless cartelIn
            @coalitionColor = '#454157'  
        end     
      }
    end

    def main
      @myYears = helpers.get_years  
      @states = State.all.sort
      @cities = City.all.sort_by{|city|city.name}
      @county_search_input = "query[county_id]"
      session[:page] = nil
      session[:params] = nil

      @myQueries = [
        {caption:I18n.t("organizations.columns.events"), box_id:"killing_query_box", name:"for_killing"},
      {caption:I18n.t("organizations.columns.victims"), box_id:"victim_query_box", name:"for_victim"},
      # {caption:"Fuentes", box_id:"source_query_box", name:"for_source"},
      ]

      @victim_checkboxes = [
        {caption: I18n.t("organizations.columns.name"), name: "query[victim_name]"},
        {caption: I18n.t("organizations.columns.alias"), name: "query[victim_alias]"},
        {caption: I18n.t("organizations.columns.sex"), name: "query[victim_gender]"},
        {caption: I18n.t("organizations.columns.age"), name: "query[victim_age]"},
        {caption: I18n.t("organizations.columns.features"), name: "query[victim_boolean]"},
      ]

      @state_checkboxes = [
        {caption: I18n.t("organizations.columns.name"), name: "query[state_name]"},
        {caption: I18n.t("organizations.columns.acronym"), name: "query[state_acronym]"},
        {caption: I18n.t("organizations.columns.code"), name: "query[state_code]"},
        {caption: I18n.t("organizations.columns.population"), name: "query[state_population]"},
      ]

      @county_checkboxes = [
        {caption: I18n.t("organizations.columns.name"), name: "query[county_name]"},
        {caption: I18n.t("organizations.columns.code"), name: "query[county_full_code]"},
        {caption: I18n.t("organizations.columns.population"), name: "query[county_population]"},
        {caption: I18n.t("organizations.columns.metro_zone"), name: "query[city_name]"},
      ]

      @event_checkboxes = [
        {caption: I18n.t("organizations.columns.date"), name: "query[event_date]"},
        {caption: I18n.t("organizations.columns.sources"), name: "query[event_sources]"},
        {caption: I18n.t("organizations.columns.victims_count"), name: "query[killed_count]"},
        {caption: I18n.t("organizations.columns.aggressors_count"), name: "query[aggresor_count]"},
        {caption: I18n.t("organizations.columns.place_type"), name: "query[type_of_place]"},
        {caption: I18n.t("organizations.columns.weapons"), name: "query[weapons]"},
        {caption: I18n.t("organizations.columns.vehicles_count"), name: "query[killer_vehicle_count]"},
        {caption: I18n.t("organizations.columns.features"), name: "query[killing_boolean]"},

      ]

      @source_checkboxes = [
        {caption: I18n.t("organizations.columns.date"), name: "query[source_publication]"},
        {caption: I18n.t("organizations.columns.medium_link"), name: "query[source_organization]"},
        {caption: I18n.t("organizations.columns.author"), name: "query[source_member]"},
        {caption: I18n.t("organizations.columns.incidents"), name: "query[event_description]"},
      ]

      @events = Event.all
      @killings = Killing.all
      @victims = Victim.all
      @sources = Source.all
      # @papers = Division.where(:scian3=>510).last.organizations
    end

  def new
    @county_search_input = "query"
    @organization_header = form_header("account_balance",I18n.t("organizations.new.title"))
    @states = State.all
    @sectors = Sector.all.sort_by{|record| record.scian2}
    @organization_text_inputs = [
      {field_name: "name", caption: I18n.t("organizations.columns.name"), selector: "organization_name_selector"},
      {field_name: "legal_name", caption: I18n.t("organizations.new.legal_name"), selector: "organization_legal_name_selector"},
      {field_name: "rfc", caption: I18n.t("organizations.new.rfc"), selector: "organization_rfc_selector"},
      {field_name: "acronym", caption: I18n.t("organizations.new.acronym"), selector: "organization_acronym_selector"},
    ]
  end

  def create_organization
    myName = create_organization_params[:name]
    myrfc = create_organization_params[:rfc]
    myAcronym = create_organization_params[:acronym]
    myCounty = create_organization_params[:county_id]
    thisDivision = create_organization_params[:division_id]
    Organization.create(:name=>myName,:rfc=>myrfc,:acronym=>myAcronym,:county_id=>myCounty)
    Organization.last.avatar.attach(create_organization_params[:avatar])
    myDivision = Division.find(thisDivision)
    targetOrganization = Organization.last
    unless targetOrganization.divisions.include? (myDivision) 
      targetOrganization.divisions << myDivision
    end
    redirect_to "/organizations/new"
  end

  def getDivisions
      targetSector = getDivisions_params[:sector_id].to_i
      targetDivisions = Sector.find(targetSector).divisions
      render json: {divisions: targetDivisions}     
  end


  def getMembers
      targetOrganization = params[:organization_id].to_i
      targetMembers = Organization.find(targetOrganization).members
      render json: {members: targetMembers}   
  end

  def get_cartels
    term = helpers.search_normalize(params[:myString])
    myCartels = Sector.where(:scian2=>98).last.organizations.where(:active=>true).uniq
    matches = []
    myCartels.sort_by { |cartel| cartel.name.to_s }.each do |cartel|
      names = [cartel.name, cartel.acronym, *Array(cartel.alias)].reject(&:blank?)
      next unless names.any? { |n| helpers.search_normalize(n).include?(term) }
      matches << {
        id: cartel.id,
        name: cartel.name,
        type: helpers.league_label(cartel.league),
        color: cartel.color
      }
    end
    render json: { total: matches.size, items: matches.first(10) }
  end

  def load_organizations
    banned = [
      "Cártel Zicuirán Nueva Generación",
      "Migueladas"
    ]

    divisions = [
      {:slot=>11,:scian3=>981,:name=>"Narcotráfico"},
      {:slot=>12,:scian3=>982,:name=>"Narcomenudeo"},
      {:slot=>13,:scian3=>983,:name=>"Extorsión"},
      {:slot=>14,:scian3=>984,:name=>"Mercado Ilícito de Hidrocarburos"},
      {:slot=>15,:scian3=>985,:name=>"Trata y tráfico de personas"},
      {:slot=>16,:scian3=>986,:name=>"Tráfico de armas"},
      {:slot=>17,:scian3=>987,:name=>"Robo de ferrocarril"},
      {:slot=>18,:scian3=>988,:name=>"Robo de transportistas"},
      {:slot=>19,:scian3=>989,:name=>"Tala clandestina"},
      {:slot=>20,:scian3=>991,:name=>"Contrabando de mercancías"},
      {:slot=>21,:scian3=>992,:name=>"Lavado de dinero"},
      {:slot=>22,:scian3=>994,:name=>"Fraude"},
      {:slot=>23,:scian3=>993,:name=>"Actos de terrorismo"},
      {:slot=>24,:scian3=>995,:name=>"Vandalismo"},
      {:slot=>25,:scian3=>996,:name=>"Robo a comercio"},
      {:slot=>26,:scian3=>997,:name=>"Robo a casa habitación"},
      {:slot=>27,:scian3=>998,:name=>"Robo de vehículo"},
      {:slot=>28,:scian3=>993,:name=>"Piratería"},
      {:slot=>29,:scian3=>1000,:name=>"Autogobierno penitenciario"}
    ]

    myFile = load_organizations_params[:file]
    table  = CSV.parse(File.read(myFile))

    # --- 1. Asegurar que existan todas las organizaciones del CSV ---
    table.each do |row|
      row = row.map { |e| e&.strip.presence }   # "" => nil
      next if row[0].blank?

      if Organization.find_by(name: row[0]).nil?
        puts "NEW ORGANIZATION: #{row[0]}"
        Organization.create!(name: row[0])
      end
    end

    # --- 2. Actualizar información ---
    table.each do |row|
      row = row.map { |e| e&.strip.presence }   # normaliza celdas
      org_name = row[0]
      next if org_name.blank?

      # OMITIR ORGANIZACIONES BANEADAS
      next if banned.include?(org_name)

      targetOrganization = Organization.find_by(name: org_name)
      next if targetOrganization.nil?          # por seguridad

      # UPDATE GENERAL INFO
      targetActive = (row[1] == "Activa")

      myAcronym = row[4] # ya viene strip / presence
      targetOrganization.update(
        acronym:   myAcronym,
        league:    row[5],
        subleague: row[6],
        active:    targetActive
      )

      # UPDATE DIVISIONS
      generalDivision = Division.find_by(scian3: 980)

      target_division_ids = []
      target_division_ids << generalDivision.id if generalDivision

      divisions.each do |y|
        myDivision = Division.find_by(scian3: y[:scian3])
        next unless myDivision

        if row[y[:slot]] == "1"
          puts "ACTIVITY HIT: #{targetOrganization.name} -> #{y[:name]}"
          target_division_ids << myDivision.id
        end
      end

      targetOrganization.division_ids = target_division_ids.uniq

      # --- UPDATE PARENT, ORIGIN, ALLIES, RIVALS ---

      # Alias (x[3]): siempre pisamos, incluso si viene vacío (=> [])
      aliases = (row[3] || "")
                  .split(";")
                  .map { |n| n.strip }
                  .reject(&:blank?)
      targetOrganization.update(alias: aliases)

      # Parent (x[7]): si viene nombre, buscamos; si no, lo limpiamos
      parent_name = row[7] # ya strip/presence
      parent = parent_name.present? ? Organization.find_by(name: parent_name) : nil
      targetOrganization.update(parent_id: parent&.id)

      # Origin (x[8]): tú ya lo guardas como lista de strings
      origins = (row[8] || "")
                  .split(";")
                  .map { |n| n.strip }
                  .reject(&:blank?)
      targetOrganization.update(origin: origins)

      # Allies (x[9]): siempre sobreescribimos, lista de IDs
      ally_names = (row[9] || "")
                    .split(";")
                    .map { |n| n.strip }
                    .reject(&:blank?)

      ally_ids = ally_names.map do |name|
        org = Organization.find_by(name: name)
        org&.id
      end.compact

      targetOrganization.update(allies: ally_ids)

      # Rivals (x[10]): siempre sobreescribimos, lista de IDs
      rival_names = (row[10] || "")
                     .split(";")
                     .map { |n| n.strip }
                     .reject(&:blank?)

      rival_ids = rival_names.map do |name|
        org = Organization.find_by(name: name)
        org&.id
      end.compact

      targetOrganization.update(rivals: rival_ids)
    end

    # --- 3. Normalizar ligas en carteles activos ---
    cartels = Sector.where(scian2: 98).last.organizations.where(active: true).uniq

    cartels.each do |cartel|
      clearLeague   = cartel.league   unless cartel.league.nil?
      clearSubleague = cartel.subleague unless cartel.subleague.nil?
      cartel.update(league: clearLeague, subleague: clearSubleague)
    end

    helpers.recyprocal_organizations
    helpers.update_league

    session[:filename]     = load_organizations_params[:file].original_filename
    session[:load_success] = true

    redirect_to "/datasets/load"
  end


  def load_organization_events

    myCategories = [
      "Abatimiento en operativo",
      "Agresión a civiles",
      "Agresión a servidores públicos",
      "Base social criminal",
      "Bloqueo de vías de comunicación",
      "Denuncia ciudadana",
      "Desplazamiento forzado",
      "Detención de alto perfil",
      "Ejecución de integrantes",
      "Enfrentamiento con autoridades",
      "Enfrentamiento con civiles",
      "Fuga penitenciaria",
      "Narcomensaje",
      "Operativo de instituciones de seguridad",
      "Presencia registrada en investigación académica",
      "Presencia registrada en medios",
      "Presencia registrada por autoridades",
      "Reclutamiento",
      "Servidores públicos con vínculos criminales"
    ] 
    
    myFile = load_organization_events_params[:file]
    table = CSV.parse(File.read(myFile))

    table.each{|x|
      countyString = x[1].to_i
      countyString = countyString + 100000
      countyString = countyString.to_s
      countyString = countyString[1..-1]
      x = x.collect{ |e| e ? e.strip : e }
      if Lead.where(:legacy_id=>x[0]).empty?
        if myCategories.include? x[8]
          unless Organization.where(:name=>x[3]).empty?
            myOrganization = Organization.where(:name=>x[3]).last.id
            # Parse date in YYYY-MM-DD format
            date_str = x[9].strip
            if date_str.match?(/^\d{4}-\d{2}-\d{2}$/)
              # Format: YYYY-MM-DD, extract year and month
              year = date_str[0,4]
              month = date_str[5,2]
              myString = year + "_" + month
            else
              # Fallback to old format: DD/MM/YY
              myString = x[9][6..-1]+"_"+x[9][3,2]
            end
            print x[9]+"\n"
            print myString
            myMonth =  Month.where(:name=>myString).last.id
            unless x[2].nil? 
              towns = []
              townArr = x[2].split(";")
              townArr.each{|townName|
                unless County.where(:full_code=>countyString).empty?
                  unless County.where(:full_code=>countyString).last.towns.where(:name=>townName).empty?
                    thisTown = County.where(:full_code=>countyString).last.towns.where(:name=>townName).last.full_code
                    towns.push(thisTown)
                  else
                    towns.push(countyString+"0000")
                  end
                else
                  state_code = countyString[0..1]
                  towns.push("#{state_code}0000000")
                end
                towns = towns.uniq
              }
            else
              towns = [countyString+"0000"]
            end

towns.each do |town|
  town_record = Town.where(full_code: town).last

  unless town_record
    state_code = town[0..1]  # Extrae el código del estado desde el town code original
    fallback_code = "#{state_code}0000000"
    town_record = Town.find_by(full_code: fallback_code)
  end

  next unless town_record  # Evita errores si aún así no se encuentra

  # ADD EVENT AND SOURCES
  Event.create(
    organization_id: myOrganization,
    town_id: town_record.id,
    event_date: x[9],
    month_id: myMonth
  )

  (10..14).each do |y|
    Source.create(url: x[y])
    mySource = Source.last
    unless Event.last.sources.include?(mySource)
      Event.last.sources << mySource
    end
  end

  # ADD LEAD
  myEvent = Event.last.id
  Lead.create(legacy_id: x[0], category: x[8], event_id: myEvent)
end
            
            # ADD MEMBERS
             unless Organization.where(:name=>x[3]).empty?
              unless x[4].nil? && x[7].nil?
                if Organization.where(:name=>x[3]).last.members.where(:firstname=>x[4],:lastname1=>x[5],:lastname2=>x[7]).empty?
                  myAlias = nil
                  unless x[7].nil?
                    myAlias = x[7].split(";")
                  end
                  Member.create(:organization_id=>myOrganization,:firstname=>x[4],:lastname1=>x[5],:lastname2=>x[7], :alias=>myAlias)
                end
              end
            end
          end
        end
      else
        if myCategories.include? x[8]
          myLead = Lead.where(:legacy_id=>x[0])
          myLead.update(:category=>x[8])
        end 
      end
    }

    session[:filename] = load_organization_events_params[:file].original_filename
    session[:load_success] = true

    redirect_to "/datasets/load"
  end

  def load_organization_territory
    cartels = Sector.where(:scian2=>98).last.organizations.where(:active=>true).uniq
    cartels.each{|cartel|
      cartel.towns.clear
    }

    myFile = load_organization_events_params[:file]
    table = CSV.parse(File.read(myFile))

    table.each do |x|
      x = x.map { |e| e ? e.strip : e }

      next if x[2].nil?
      targetOrganization = Organization.find_by(name: x[2])
      next if targetOrganization.nil?

      towns = []
      county_code = x[0].to_i + 100_000
      county_code_str = county_code.to_s[1..-1]  # ejemplo: "02007"

      county = County.find_by(full_code: county_code_str)

      # Definir pseudoTown de respaldo (e.g., "020000000" para Baja California)
      fallback_town_code = "#{county_code_str[0..1]}0000000"
      fallback_town = Town.find_by(full_code: fallback_town_code)

      if county
        pseudo_town = Town.find_by(full_code: "#{county_code_str}0000") || fallback_town
      else
        pseudo_town = fallback_town
      end

      towns << pseudo_town if pseudo_town.present?

      # Procesar los nombres de towns (columna x[1])
      unless x[1].nil?
        x[1].split(";").each do |town_name|
          town_name = town_name.strip
          town = county&.towns&.find_by(name: town_name) || fallback_town
          towns << town if town.present? && !towns.include?(town)
        end
      end

      # Asociar towns a la organización si no existen ya
      towns.each do |town|
        if town && targetOrganization.towns.where(full_code: town.full_code).blank?
          targetOrganization.towns << town
        end
      end
    end

    session[:filename] = load_organization_territory_params[:file].original_filename
    session[:load_success] = true
    redirect_to "/states/conflict_analysis"
  end

  def new_name
    myOrganization = Organization.find(new_name_params[:cartel_id])
    legacy_names = myOrganization.legacy_names
    myHash = {
      :name=> myOrganization.name,
      :change_date=> Date.today
    }
    legacy_names.push(myHash)
    myOrganization.alias.each{|myString| myString.strip!}
    aliasArr = myOrganization.alias
    aliasArr.push(myOrganization.name)
    myOrganization.update(:alias=>aliasArr)
    myOrganization.update(:name=>new_name_params[:new_name], :legacy_names=>legacy_names)
    if  myOrganization.alias.include? new_name_params[:new_name]
      myOrganization.alias.delete(new_name_params[:new_name])
    end
    redirect_to "/datasets/load"
  end

  def get_type_title(types)
    if types.count == 1
      if types[0][:name] == "Banda"
        myString = I18n.t("organizations.type_titles.gangs")
      elsif types[0][:name] == "Mafia"
        myString = I18n.t("organizations.type_titles.mafias")
      else
        myString = I18n.t("organizations.type_titles.cartels")
      end
    elsif types.count == 2
      if types.pluck(:name).include? "Banda" 
        if types.pluck(:name).include? "Mafia" 
          myString = I18n.t("organizations.type_titles.mafias_gangs")
        else
          myString = I18n.t("organizations.type_titles.cartels_gangs")
        end
      else
        myString = I18n.t("organizations.type_titles.cartels_mafias")
      end 
    else
      myString = I18n.t("organizations.type_titles.reported_presence")
    end
    return myString
  end

  def profile
    @user = User.find(session[:user_id])
    unless @user.member&.organization.present?
      redirect_to '/intro', alert: 'No tienes una organización asignada.'
    end
  end

  def frontpage
    previousYears = [
      {:year=>"2007",:victims=>2826},
      {:year=>"2008",:victims=>6837},
      {:year=>"2009",:victims=>9614},
      {:year=>"2010",:victims=>15266},
      {:year=>"2011",:victims=>15768},
      {:year=>"2012",:victims=>13675},
      {:year=>"2013",:victims=>11269},
      {:year=>"2014",:victims=>8004},
      {:year=>"2015",:victims=>8122},
      {:year=>"2016",:victims=>12224},
      {:year=>"2017",:victims=>18946}
    ]
    victimYearsArr = Cookie.where(:category=>"api").last.data[0][:years]
    @yearData = previousYears.append(*victimYearsArr)
    @yearData[0][:change] = "--"
    (1..@yearData.length-1).each{|x|
      change = @yearData[x][:victims]/@yearData[x-1][:victims].to_f
      @yearData[x][:change] = ((change - 1)*100).round(1)
    }

    colorAxis = ["#2f8f8f", "#ef974e", "#3ebf3e", "#757575"]
    @stateData = Cookie.where(:category=>"api").last.data[0][:topStates]
    (0..3).each{|x|
      @stateData[x][:color] = colorAxis[x]
    }

    @placeData = Cookie.where(:category=>"api").last.data[0][:topCounties]
    (0..3).each{|x|
      @placeData[x][:color] = colorAxis[x]
    }

    @countyMapData = Cookie.where(:category=>"api").last.data[0][:countyVictimsMap]

    render :layout => false
  end

   def send_file
      recipient = User.find(session[:user_id])
      current_date = Date.today.strftime
      downloadCounter = recipient.downloads
      downloadCounter += 1
      recipient.update(:downloads=>downloadCounter)
      
      # ADDING STRING TO STATE FILE
      mapData = Cookie.where(:category=>"send_map_data").last.data
      if mapData.count > 1
        file_name = "Organizaciones_"+downloadCounter.to_s+"_"+current_date+".csv"
      else 
        if mapData[0] < 10
          trueCode = "0"+mapData[0].to_s  
        else
          trueCode = mapData[0]
        end
        myState = State.where(:code=>trueCode).last
        file_name = "Organizaciones_"+myState.shortname+"_"+downloadCounter.to_s+"_"+current_date+".csv"
      end
      
      def build_file        
          myData = Cookie.where(:category=>"send_file").last.data
          CSV.generate do |writer|
              writer.to_io.write "\uFEFF"
              header = ['NOMBRE','TIPO','SUBTIPO','COALICIÓN']
              mapData = Cookie.where(:category=>"send_map_data").last.data
              validStates = State.all.sort_by{|state| state.code}
              if mapData.count > 1
                # validStates.each{|state|
                #   header.push(state.shortname)
                # }
                header =  Cookie.where(:category=>"organizations_national_file").last.data[0]
              else
              if mapData[0] < 10
                trueCode = "0"+mapData[0].to_s  
              else
                trueCode = mapData[0]
              end
                myState = State.where(:code=>trueCode).last
                allCounties = myState.counties.sort_by{|county| county.code}
                validCounties = []
                allCounties.each{|county|
                  unless county.rackets.where(:active=>true).count == 0
                    validCounties.push(county)
                    myString = county.full_code+" - "+county.name
                    header.push(myString)
                  end
                } 
              end
              writer << header
              if mapData.count > 1
                Cookie.where(:category=>"organizations_national_file").last.data[1..-1].each{|row|
                  writer << row
                }
              else
                myData.each do |id|
                  row = []
                  myCartel = Organization.find(id)
                  row.push(myCartel.name)
                  row.push(myCartel.league)
                  if myCartel.subleague
                    row.push(myCartel.subleague)
                  else 
                    row.push('N.D.') 
                  end
                  row.push(myCartel.coalition)
                  validCounties.each{|county|
                    if county.rackets.include? myCartel
                      row.push(1)
                    else
                      row.push(0)                    
                    end
                  }
                  writer << row
                end 
              end
          end
      end
          
      myFile = build_file
      respond_to do |format|
        format.html
        format.csv { send_data myFile, filename: file_name}
      end        
  end

  def send_national_file
      recipient = User.find(session[:user_id])
      current_date = Date.today.strftime
      downloadCounter = recipient.downloads
      downloadCounter += 1
      recipient.update(:downloads=>downloadCounter)
      file_name = "Organizaciones_por municipio_"+downloadCounter.to_s+"_"+current_date+".csv"
      
      def build_file_cartels_by_county
        # Pre-carga de datos
        my_counties = County.includes(:state, :rackets).sort_by(&:full_code)
        my_cartels = Sector.where(scian2: 98).last.organizations.where(active: true).distinct.order(:name).to_a

        # Encabezados
        header1 = ["-","-","-","MUNICIPIO"] + my_counties.map { |c| "#{c.name} - #{c.state.shortname}" }
        header2 = ["-","-","-","CLAVE INEGI"] + my_counties.map(&:full_code)
        header3 = ["NOMBRE","TIPO","SUBTIPO","COALICIÓN"]

        # Generación CSV
        CSV.generate do |writer|
          writer.to_io.write "\uFEFF" # Byte Order Mark para Excel
          writer << header1
          writer << header2
          writer << header3

          my_cartels.each do |cartel|
            row = [cartel.name]
            row.push(cartel.league)
            if cartel.subleague
              row.push(cartel.subleague)
            else 
              row.push('N.D.') 
            end
            row.push(cartel.coalition)

            my_counties.each do |county|
              racket_ids = county.rackets.map(&:id).to_set
              row << (racket_ids.include?(cartel.id) ? 1 : 0)
            end
            writer << row
          end
        end
      end

      myFile = build_file_cartels_by_county
      respond_to do |format|
        format.html
        format.csv { send_data myFile, filename: file_name}
      end    
  end


  private

  def organization_selection_params
    params.require(:query).permit(types: [], coalitions: [], freq_states: [])
  end

  def load_organizations_params
    params.require(:query).permit(:file)
  end

  def load_organization_events_params
    params.require(:query).permit(:file)
  end

  def load_organization_territory_params
    params.require(:query).permit(:file)
  end
    
  def password_params
    params.require(:user).permit(:mail, :password)
  end

  def create_organization_params
    params.require(:organization).permit(:name, :rfc, :acronym, :county_id, :division_id, :avatar)
    
  end

  def getDivisions_params
      params.require(:organization).permit(:sector_id)
  end

  def getMembers_params
    params.require(:source).permit(:organization_id)
  end

  def getFields_params
    params.require(:query).permit(:general)
  end

  def new_name_params
    params.require(:query).permit(:cartel_id, :new_name)
  end
end
