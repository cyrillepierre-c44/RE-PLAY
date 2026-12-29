Rails.application.routes.draw do
  devise_for :users, controllers: { registrations: "users/registrations", passwords: "users/passwords" }
  resources :users, only: [:index] do
    post :qr_codes, on: :collection, action: :create_qr_codes
    member do
      get :qr_code
      post :qr_code, action: :create_qr_code
      delete :qr_code, action: :destroy_qr_code
      patch :disable
      patch :enable
      patch :toggle_admin
      patch :toggle_quality_manager
      get :skills
      patch :skills, action: :toggle_skill
    end
  end
  root to: "pages#home"

  # Connexion par QR code (le jeton est après le « # » de l'adresse, lu par la page)
  get "qr", to: "qr_sessions#new", as: :qr_login
  post "qr", to: "qr_sessions#create"

  # Choix du poste à la connexion, et changement de poste en cours de journée
  get "poste", to: "work_sessions#new", as: :post_choice
  post "poste", to: "work_sessions#create"

  resources :boxes, only: %i[index show new create edit update] do
    resources :toys, only: %i[new create] do
      collection do
        post :quick_discard
      end
    end
    member do
      patch :toggle_empty
      patch :restore
    end
  end

  resources :boxes, only: [:destroy]
  resources :toys, only: %i[index show destroy edit update] do
    member do
      get :verify
      patch :confirm_verify
      get :price
      patch :confirm_price
      get :edit_refusal
      patch :update_refusal
      delete :cancel_refusal
      patch :restore
      patch :toggle_sold
      post :refresh_price
      patch :reassign
    end
    collection do
      delete :purge_deleted
      post :refresh_missing_prices
      get :refresh_prices_status
      post :cancel_price_refresh
    end
  end

  get "about_us", to: "pages#about_us"
  get "onboarding", to: "pages#onboarding"
  get "enjoue", to: "pages#enjoue"
  get "procedures", to: "pages#procedures"
  get "procedures/:slug", to: "pages#procedure", as: :procedure

  # Pages légales et support — publiques (accessibles sans compte)
  get "mentions-legales", to: "pages#mentions_legales", as: :mentions_legales
  get "confidentialite", to: "pages#confidentialite"
  get "cgu", to: "pages#cgu"
  get "aide", to: "pages#aide"

  get "equipe/cyrille-pierre", to: "pages#cyrille_pierre", as: :cyrille_pierre
  get "equipe/marc-thomas", to: "pages#marc_thomas", as: :marc_thomas
  get "equipe/loic-laplagne", to: "pages#loic_laplagne", as: :loic_laplagne

  get "dashboard/export_csv", to: "pages#export_csv", as: :dashboard_export_csv
  get "dashboard/quality_detail", to: "pages#quality_detail", as: :dashboard_quality_detail
  get "dashboard", to: "pages#dashboard"
  resource :quality_setting, only: [:update]
  get "projet", to: "pages#projet"
  get "projet/:devis", to: "pages#projet", as: :projet_devis
  resources :projet_leviers, only: [:update]

  # Healthcheck (UptimeRobot) — sans authentification, renvoie 200 si l'app boote
  get "up" => "rails/health#show", as: :rails_health_check

  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest, defaults: { format: :json }
  get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  match "/404", to: "errors#not_found", via: :all
  match "/500", to: "errors#internal_server_error", via: :all
end
