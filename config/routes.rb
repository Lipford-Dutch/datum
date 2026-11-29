Rails.application.routes.draw do
  resource :setup, only: %i[ show create ]
  resource :session, only: %i[ new create destroy ]

  get  "join/:token", to: "joins#show", as: :join
  post "join/:token", to: "joins#create"
  get  "reset/:token", to: "password_resets#show", as: :password_reset
  patch "reset/:token", to: "password_resets#update"

  # Owners only. Invites come first so /members/invites is not read as a member id.
  namespace :members do
    resources :invites, only: %i[ create destroy ]
  end
  resources :members, only: %i[ index update ] do
    scope module: :members do
      resource :deactivation, only: %i[ create destroy ]
      resource :reset_link, only: :create
    end
  end

  resource :account, only: %i[ show update ] do
    resource :password, only: :update, module: :accounts
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  root "home#show"
end
