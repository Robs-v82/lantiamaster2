Rails.application.routes.draw do
    root 'users#intro'
    get 'users/index'
    post 'states/load_irco'
    post 'states/load_icon'
    post 'counties/load_irco'
    get 'counties/low_risk'
    get 'counties/high_risk'
    get 'counties/destinations'
    get 'counties/irco'
    get 'states/irco'
    get 'states/icon'
    get 'states_and_counties_api' => 'datasets#states_and_counties_api'
    get 'year_victims_api' => 'datasets#year_victims_api'
    get 'year_victims' => 'datasets#year_victims'
    get 'state_victims_api' => 'datasets#state_victims_api'
    get 'state_victims' => 'datasets#state_victims'
    get 'county_victims_api' => 'datasets#county_victims_api'
    get 'county_victims' => 'datasets#county_victims'
    get 'county_victims_map_api' => 'datasets#county_victims_map_api'
    get 'county_victims_map' => 'datasets#county_victims_map'
    get 'featured_state_api' => 'datasets#featured_state_api'
    get 'featured_county_api' => 'datasets#featured_county_api'
    get 'loadApi' => 'datasets#loadApi'
    get 'organizations/index'
    get 'organizations/back_query'
    post 'members/detentions'
    get 'members/detainees'
    get 'members/new_query'
    get 'members/detainees_freq_api'
    get 'quarters/ispyv'
    get 'months/reports' => 'months#reports'
    get 'datasets/show'
    get 'datasets/load'
    get 'datasets/api_control'
    get 'datasets/load_featured_state'
    get 'datasets/load_featured_county'
    get 'sources/twitter'
    get 'organizations/get_cartels/:myString' => 'organizations#get_cartels'
    post 'organizations/load_organizations'
    post 'organizations/load_organization_events'
    post 'organizations/load_organization_territory'
    get 'organizations/api'
    get 'queries/mapOff'
    get 'queries/mapOn'
    get 'password' => 'organizations#password'
    get 'organizations/logout' => 'organizations#logout'
    post 'organizations/login' => 'organizations#login'
    get 'organizations/profile' => 'organizations#profile'
    get 'intro' => 'users#intro'
    get 'organizations/main' => 'organizations#main'
    post 'counties/getCounties' => 'counties#getCounties'
    post 'towns/getTowns' => 'towns#getTowns'
    get 'sources/twitter'=>'sources#twitter'
    get 'events/killings'=>'events#killings'
    post 'events/create_killing'=>'events#create_killing'
    get 'events/victims/:killed_count' => 'events#victims'
    post 'events/create_victim' => 'events#create_victims'
    post 'events/create_single_victim' => 'events#create_single_victim'
    get 'organizations/new' => 'organizations#new'
    post 'organizations/create_organization' => 'organizations#create_organization'
    post 'organizations/getDivisions' => 'organizations#getDivisions'
    post 'organizations/getMembers/:organization_id' => 'organizations#getMembers' 
    get 'send_query' => 'events#send_query'
    post 'send_query' => 'events#send_query'
    get 'pageback/:index' => 'queries#pageback'
    get 'pageforward/:index' => 'queries#pageforward'
    get 'pageback' => 'events#pageback'
    get 'pageforward' => 'events#pageforward'
    post 'queries/get_months' => 'queries#get_months'
    post 'queries/get_regular_months' => 'queries#get_regular_months'
    post 'queries/get_quarters' => 'queries#get_quarters'
    post 'states/getStates' => 'states#getStates'
    post 'states/getCities' => 'states#getCities'
    get 'queries/files' =>'queries#files'
    get 'queries/send_file/:catalogue/:extension' => 'queries#send_file'
    get 'victims/send_file/:extension/:timeframe.csv' => 'victims#send_file'
    get 'members/send_file/:extension/:timeframe.csv' => 'members#send_file'
    get 'queries/send_query_file/:extension' => 'queries#send_query_file'
    get 'queries/test_xlsx' => 'queries#test_xlsx', as: "test"
    post 'datasets/load_ensu' 
    post 'datasets/load_briefing' 
    post 'months/load_violence_report'
    post 'months/load_social_report'
    post 'months/load_forecast_report' 
    post 'months/load_crime_victim_report' 
    post 'months/header_selector/:month' => 'months#header_selector'
    get 'datasets/victims_query'
    post 'datasets/victims_query' => 'datasets#post_victim_query'
    post 'members/query' => 'members#query'
    post 'organizations/organizations_query' => 'organizations#post_query'
    get 'organizations/organizations_query/:code' => 'organizations#get_query'
    get 'datasets/victims'
    get 'datasets/basic'
    post 'counties/getCheckboxCounties/:id' => 'counties#getCheckboxCounties'
    get 'organizations/show/:id' => 'organizations#show'
    get 'organizations/query' => 'organizations#query'
    get 'counties/set_index_county/:id' => 'counties#set_index_county'
    get 'datasets/load_victim_freq_table'
    post 'organizations/new_name' => 'organizations#new_name'
    post 'victims/query'
    get 'victims/new_query'
    post 'victims/load_victims'
    get 'victims' => 'victims#victims'
    get 'victims/national_api'
    get 'victims/national/:timeframe/:placeframe' => 'victims#national_inputs'
    get 'victims/national_joint'
    get 'victims/national_annual_state'
    get 'victims/national_annual_city'
    get 'victims/test'
    get 'victims/states_api'
    get 'victims/reset_map'
    get 'victims/county_query/:code' => 'victims#county_query'
    get 'victims/green_query'
    get 'counties/autocomplete/:myString' => 'counties#autocomplete'
    get 'states/conflict_analysis'
    post 'states/stateIndexHash'
    get 'users/preloader'
    get 'counties/testmap'
    get 'frontpage' => 'organizations#frontpage'
    get 'states/send_file.csv' => 'states#send_file'
    get 'counties/send_file.csv' => 'counties#send_file'
    get 'states/send_icon.csv' => 'states#send_icon'
    get 'organizations/send_file.csv' => 'organizations#send_file'
    get 'organizations/send_national_file.csv' => 'organizations#send_national_file'
    get 'datasets/downloads'
    get 'datasets/terrorist_panel'
    post 'datasets/upload_hits'
    post 'datasets/upload_members'
    get '/datasets/download_invalid_members', to: 'datasets#download_invalid_members', as: 'download_invalid_members'
    get 'datasets/terrorist_search'
    get 'datasets/search'
    get 'datasets/members_search'
    get 'datasets/state_members/:code' => 'datasets#state_members'
    post 'datasets/members_query'
    get 'datasets/members_outcome'
    get 'datasets/hit_text/:hit_id/:member_id' => 'datasets#hit_text', as: :hit_text
    post '/web_scrape', to: 'datasets#web_scrape', as: :web_scrape
    post '/datasets/download_scraped_links', to: 'datasets#download_scraped_links', as: :download_scraped_links
    # get 'datasets/:type/:cell' => 'datasets#sort'
    get 'datasets/redirect_to_outcome/:id', to: 'datasets#redirect_to_outcome', as: 'redirect_to_outcome'
    get 'datasets/members_outcome_pdf', to: 'datasets#members_outcome_pdf', as: :members_outcome_pdf

    get 'datasets/clear_members', to: 'datasets#clear_members'
    get 'datasets/clear_state_members/:code', to: 'datasets#clear_state_members'
    post 'datasets/merge_members', to: 'datasets#merge_members'
    post 'datasets/ignore_conflict', to: 'datasets#ignore_conflict'
    get '/sesion', to: redirect('/')
    get 'datasets/download_state_rackets/:code', to: 'datasets#download_state_rackets', as: 'download_state_rackets'
    patch 'datasets/:id/update_name', to: 'datasets#update_name', as: :update_member_name
    post '/datasets/add_member_link', to: 'datasets#add_member_link', as: :add_member_link
    post '/datasets/:member_id/fake_identities', to: 'datasets#create_fake_identity'
    post '/notes/:member_id/notes', to: 'notes#create', as: 'create_member_note'
    post '/datasets/upload_linked_organization', to: 'datasets#upload_linked_organization'
    # get "/session_probe", to: "probes#session_probe"
    resources :password_resets, only: [:create, :edit, :update], param: :token
    # config/routes.rb
    get  "/reauth", to: "reauth#new"
    post "/reauth", to: "reauth#create"
    get  "/verify_email", to: "email_verifications#verify", as: :verify_email
    # (opcional) si quieres un endpoint para reenviar:
    post "/verify_email", to: "email_verifications#send_link"
    get "/welcome", to: "welcome#show", as: :verify_and_set_password

    get  "/mfa/setup",     to: "mfa#setup"
    post "/mfa/enable",    to: "mfa#enable"
    get  "/mfa/challenge", to: "mfa#challenge"
    post "/mfa/verify",    to: "mfa#verify"
    post "/mfa/disable",   to: "mfa#disable"

    get 'users/admin'
    get 'users/new'
    get 'users/edit'
    post 'users/create'
    get  'users/bulk_new',    to: 'user_imports#new',    as: :users_bulk_new
    post 'users/bulk_create', to: 'user_imports#create', as: :users_bulk_create
    get  'users/bulk_progress/:batch_id', to: 'user_imports#progress', as: :users_bulk_progress
    post "users/:id/subscription", to: "users#update_subscription", as: :update_user_subscription

    namespace :api, defaults: { format: :json } do
      namespace :v1 do
        post "members/search",            to: "members#search"
        post "internal/hits",                       to: "internal#create_hit"
        post "internal/hits/:hit_id/pdf_snapshot",  to: "internal#upload_hit_pdf_snapshot"
        post "internal/hits/:hit_id/members",       to: "internal#add_members_to_hit"
        post "internal/members",                    to: "internal#create_member"
        post "internal/member_links",               to: "internal#add_member_link"
        post "internal/members/:member_id/fake_identities", to: "internal#create_fake_identity"
        post "internal/members/merge",              to: "internal#merge_members"
        get  "organizations/criminal",    to: "organizations#criminal"
      end
    end

    get  "agent/detentions",                  to: "agent#detentions",       as: :agent_detentions
    get  "agent/detentions/agente",           to: "agent_review#index",     as: :agent_review
    post "agent/detentions/agente/feedback",  to: "agent_review#create_feedback",  as: :agent_review_feedback
    post "agent/detentions/agente/feedback/:id/archive", to: "agent_review#archive_feedback", as: :agent_review_archive_feedback
    get  "agent/detentions/search",           to: "agent#search",           as: :search_agent_detentions
    get  "agent/detentions/diagnose",         to: "agent#diagnose",         as: :diagnose_agent_detentions
    post "agent/detentions/deduplicate",      to: "agent#deduplicate",      as: :deduplicate_agent_detentions
    post "agent/detentions/extract_batch",    to: "agent#extract_batch",    as: :extract_batch_agent_detentions
    post "agent/detentions/extract_url",      to: "agent#extract_url",      as: :extract_url_agent_detentions
    get  "agent/criminal_members",            to: "agent#criminal_members", as: :agent_criminal_members
    get  "agent/criminal_members/search",     to: "agent#search_criminal_members", as: :search_agent_criminal_members
    get  "agent/monthly_captures",            to: "agent#monthly_captures", as: :agent_monthly_captures
    get  "agent/monthly_captures/export",     to: "agent#monthly_captures_export", as: :agent_monthly_captures_export
    post "agent/detention_captures/:id/create_hit", to: "agent#create_hit_from_capture", as: :create_hit_from_capture
    post "agent/detention_captures/:id/create_member", to: "agent#create_member_from_capture", as: :create_member_from_capture
    post "agent/hits/:id/upload_pdf_snapshot", to: "agent#upload_hit_pdf_snapshot", as: :upload_agent_hit_pdf_snapshot
    patch "agent/detention_captures/:id",     to: "agent#update_capture",   as: :update_agent_detention
    delete "agent/detention_captures/:id",    to: "agent#delete_capture",   as: :delete_agent_detention
    get   "agent/get_organizations",          to: "agent#get_organizations", as: :get_organizations
    get   "agent/get_states",                 to: "agent#get_states",        as: :get_states
    get   "agent/get_counties",               to: "agent#get_counties",      as: :get_counties
    get   "agent/get_roles",                  to: "agent#get_roles",         as: :get_roles
    post  "agent/detentions/log_client_validation", to: "agent#log_client_validation", as: :log_client_validation_agent_detentions

    get  "agent/media_monitoring",            to: "agent#media_monitoring", as: :agent_media_monitoring
    get  "agent/media_monitoring/search",     to: "agent#search_media",     as: :search_agent_media_monitoring
    post "agent/media_monitoring/extract_batch", to: "agent#extract_media_batch", as: :extract_media_batch_agent
    post "agent/media_monitoring/extract_url",   to: "agent#extract_media_url",   as: :extract_media_url_agent
    get  "agent/media_hits",                  to: "agent#media_hits",       as: :agent_media_hits
    patch "agent/media_hits/:id",             to: "agent#update_media_hit", as: :update_agent_media_hit
    delete "agent/media_hits/:id",            to: "agent#delete_media_hit", as: :delete_agent_media_hit

    get  "bulk_member_queries/pdf/:id",          to: "bulk_queries#bulk_query_pdf", as: :bulk_query_pdf
    get  "bulk_member_queries/results_pdf/:id", to: "bulk_queries#download_bulk_results_pdf", as: :download_bulk_results_pdf
    get  "bulk_member_queries",                  to: "bulk_queries#index",       as: :bulk_member_queries
    post "bulk_member_queries/upload",           to: "bulk_queries#upload_csv",  as: :upload_bulk_csv

    get  "organizations/admin", to: "organizations#admin"
    post "organizations/:id/set_search_level", to: "organizations#set_search_level", as: :set_org_search_level
    post "organizations/admin_create", to: "organizations#admin_create"

    get "docs/compliance"
    post "users/api_key", to: "users#generate_api_key", as: :generate_user_api_key

    get  "/datasets/easy_hits", to: "datasets#easy_hits"
    post "/datasets/easy_hits", to: "datasets#create_easy_hit"
    post "/datasets/add_members_to_hits", to: "datasets#add_members_to_hits"
    post "/datasets/add_members_to_hits_pdf", to: "datasets#add_members_to_hits_pdf"
    post "/datasets/destroy_easy_member"
    post "/datasets/upload_hit_pdf_snapshot", to: "datasets#upload_hit_pdf_snapshot"

    get  "/datasets/easy_members", to: "datasets#easy_members"
    post "/datasets/easy_members", to: "datasets#create_easy_member"

    resources :datasets do
      collection do
        get :easy_hits
      end
    end

    post '/datasets/:id/audit_member', to: 'datasets#audit_member', as: :audit_member
    get 'members/audit'
    post 'datasets/run_daily_search', to: 'datasets#run_daily_search'

    # Admin reports
    get '/admin/reportes', to: 'admin_reports#index', as: :admin_reports
    post '/admin/reportes/upload', to: 'admin_reports#upload', as: :admin_reports_upload
    get '/admin/reportes/calculate_recipients', to: 'admin_reports#calculate_recipients', as: :admin_reports_calculate_recipients
    post '/admin/reportes/approve', to: 'admin_reports#approve', as: :admin_reports_approve
    get '/admin/reportes/progreso', to: 'admin_reports#progress', as: :admin_reports_progress
    get '/admin/reportes/:id/review', to: 'admin_reports#review', as: :admin_reports_review

    # Duplicates Dashboard (Development Only)
    get '/duplicates', to: 'duplicates#index', as: :duplicates_dashboard
    get '/duplicates/level1', to: 'duplicates#level1_details', as: :duplicates_level1
    get '/duplicates/level2', to: 'duplicates#level2_details', as: :duplicates_level2
    get '/duplicates/operations', to: 'duplicates#operations_details', as: :duplicates_operations
    get '/duplicates/incomplete', to: 'duplicates#incomplete_details', as: :duplicates_incomplete
    post '/duplicates/:id/mark_as_duplicate', to: 'duplicates#mark_as_duplicate', as: :mark_duplicate
    post '/duplicates/:id/unmark', to: 'duplicates#unmark_duplicate', as: :unmark_duplicate
    get '/duplicates/export_report', to: 'duplicates#export_report', as: :duplicates_export_report

    # OFAC Pipeline
    get  "/ofac/index",          to: "ofac#index",          as: :ofac_index
    post "/ofac/execute",        to: "ofac#execute",        as: :ofac_execute
    post "/ofac/discard",        to: "ofac#discard",        as: :ofac_discard
    post "/ofac/create_member",  to: "ofac#create_member",  as: :ofac_create_member

    # Cambio de idioma (es / en)
    get "locale/:locale", to: "locales#change", as: :change_locale

end