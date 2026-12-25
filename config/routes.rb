Rails.application.routes.draw do
  resource :setup, only: %i[ show create ]
  resource :session, only: %i[ new create destroy ]

  # One-time links carry their token as ?token=, never in the path, so the
  # log's filtered path masks it ("token" is a filtered parameter).
  resource :join, only: %i[ show create ]
  resource :password_reset, only: %i[ show update ], path: "reset"

  # Owners only. Invites come first so /members/invites is not read as a member id.
  namespace :members do
    resources :invites, only: %i[ create destroy ]
  end
  resources :members, only: %i[ index update ] do
    scope module: :members do
      resource :deactivation, only: %i[ create destroy ]
      resource :removal, only: :create # #54: for good
      resource :reset_link, only: :create
    end
  end

  resource :account, only: %i[ show update ] do
    resource :password, only: :update, module: :accounts
    # M11: a person's agents, their roles and tokens.
    scope module: :accounts do
      resources :agents, only: %i[ index create update ] do
        scope module: :agents do
          resource :deactivation, only: %i[ create destroy ]
          resources :tokens, only: %i[ create destroy ]
        end
      end
    end
  end
  # M11: webhooks, owners only; each delivery can be sent again.
  resources :webhooks, only: %i[ index create show update destroy ] do
    resources :deliveries, only: [] do
      resource :resend, only: :create, module: :webhooks
    end
  end

  # Pages. Every controller here asks Access and answers 404 when it says no.
  get "tree" => "pages/trees#show", as: :page_tree
  get "tree/children" => "pages/children#index", as: :root_page_children
  get "tree/shared" => "pages/shared_with_you#index", as: :shared_with_you # M9: pages the tree cannot reach
  resources :tables, only: :create
  resources :pages, only: %i[ show create update destroy ] do
    scope module: :pages do
      resources :children, only: :index
      resource :body, only: :update
      resource :move, only: %i[ edit update ]
      resource :duplicate, only: %i[ show create update ] # #96: show is the copy's progress, update copies the rest
      # A table's fields and rows, and a row's values. The grid's JSON is here too.
      resources :fields, only: %i[ new edit create update destroy ] do
        scope module: :fields do
          resource :retype, only: %i[ edit update ]
          resource :move, only: :update
          resources :choices, only: :create # M5: the grid adds one choice
          resources :link_rows, only: :index # M6: the rows a link field can name
        end
      end
      resource :formula, only: :show # M6: the formula editor's check and preview
      resources :rows, only: %i[ index create ] do
        get :matches, on: :collection # #101: where Find's matches are
      end
      resource :values, only: :update
      # Sharing (M9): its own list or not, the members on it, its public link.
      resource :sharing, only: %i[ show update ]
      resources :shares, only: %i[ create update destroy ]
      resource :public_link, only: %i[ create destroy ]
      # Activity (M10): comments, the panel with the change log, who may be mentioned.
      resources :comments, only: %i[ create edit update destroy ]
      resource :activity, only: :show
      resources :mentions, only: :index
      resources :embeds, only: :index # M8: the picker for putting a view in a body
      # M5: a table's views (each with its own URL) and the grid's batch of cells.
      resources :views, only: %i[ show create update destroy ] do
        scope module: :views do
          resource :duplicate, only: :create
          resource :move, only: :update
          # M8: sending a form, and its public link.
          resource :submission, only: :create
          resource :form_link, only: %i[ create destroy ]
          resource :public_link, only: %i[ create destroy ] # #103: a view's public link
          # M7: a board's columns and cards, a calendar's rows in a range.
          resource :board, only: :show
          resource :calendar, only: :show
          resource :export, only: :show, defaults: { format: :csv } # M13: the view as CSV
        end
      end
      resource :cells, only: :update
      resource :clear, only: :create
      resource :bulk_action, only: :create
      resources :tasks, only: :show do
        resource :resumption, only: :create, module: :tasks
      end
      # M12: a table's rules, for members who may edit it: switching one on
      # and off, and running one now on a row to try it.
      resources :rules, only: %i[ index create show update destroy ] do
        scope module: :rules do
          resource :switch, only: :update
          resources :runs, only: :create
        end
      end
    end
  end

  # Notifications (M10): the bell, the list, marking read. Opening one marks
  # it read and goes to its page.
  namespace :notifications do
    resource :bell, only: :show
    resource :reading, only: :create # all of them
  end
  resources :notifications, only: %i[ index show ] do
    resource :reading, only: :create, module: :notifications
  end
  # The workspace's settings (owners only): the first day of the week (M7),
  # the time zone (M15) and the sample, on a screen of their own (#100).
  resource :workspace, only: %i[ show update ]

  resource :trash, only: %i[ show destroy ]
  namespace :trash do
    resources :pages, only: :destroy do
      resource :restoration, only: :create
    end
  end

  # Public links (M9): read only and signed out. The token is ?token=, never
  # in the path, so the log masks it; every request through one is rate limited.
  get "public" => "public/pages#show", as: :public_link_page
  namespace :public do
    resources :pages, only: :show
    resources :files, only: :show
    # M8: a form's public link, signed out: the form, and sending it.
    resource :form, only: %i[ show create ]
    # #103: a view's public link, signed out: the view, and a row it shows.
    resources :views, only: :show do
      resources :rows, only: :show, module: :views
    end
  end

  # M11: the REST API, version 1, for agents with a token (docs/API.md), and
  # the MCP server. Neither reads a session cookie; the web never reads a token.
  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      resources :pages, only: %i[ index show create destroy ] do
        resources :comments, only: %i[ index create ]
      end
      patch "pages/:id" => "pages#update", as: nil
      put "pages/:id/body" => "pages/bodies#update", as: nil
      resources :tables, only: :show do
        post "duplicate" => "tables/duplicates#create", as: :duplicate # #96
        resources :fields, only: :create
        resources :rows, only: %i[ index create ] do
          collection do
            post :batch, to: "rows/batches#create"
          end
        end
        resources :rules, only: %i[ index create ]
      end
      resources :fields, only: :destroy
      patch "fields/:id" => "fields#update", as: nil
      resources :rows, only: %i[ show destroy ]
      patch "rows/:id" => "rows#update", as: nil
      resources :rules, only: %i[ show destroy ] do
        patch "switch" => "rules/switches#update", as: :switch
      end
      patch "rules/:id" => "rules#update", as: nil
      resources :members, only: :index
      resource :me, only: :show, controller: "me" # #98: the token's member
      resources :webhooks, only: %i[ index show create destroy ] do
        post "ping" => "webhooks/pings#create", as: :ping
      end
      patch "webhooks/:id" => "webhooks#update", as: nil
      resource :search, only: :show
      resources :events, only: :index
      resources :tasks, only: :show, format: false, constraints: { id: %r{[^/]+} } # #120: where a background task has got; any other id is its 404
      get "skill.md" => "skills#show", as: :skill, format: false
      get "openapi.json" => "openapis#show", as: :openapi, format: false
    end
  end
  match "mcp" => "mcp#handle", via: %i[ get post delete ], format: false

  # Public zero-PII agent discovery (toggleable via DATUM_DISCOVERY=0).
  get "llms.txt" => "discovery#llms_txt", as: :llms_txt, format: false
  get ".well-known/datum.json" => "discovery#well_known", as: :well_known_datum, format: false

  # M14: the installable web app. Signed out and the same for everyone.
  get "manifest.webmanifest" => "pwa#manifest", as: :pwa_manifest
  get "service-worker.js" => "pwa#service_worker", as: :pwa_service_worker
  get "offline" => "pwa#offline", as: :offline

  # M13: importing a file into a new table, the whole workspace as files
  # (owners; the download's token is ?token=), and search.
  resources :imports, only: %i[ new create show update ] do
    scope module: :imports do
      resource :start, only: :create
      resource :cancellation, only: :create
      resource :report, only: :show
    end
  end
  resources :exports, only: %i[ index create ]
  get "exports/download" => "exports/downloads#show", as: :export_download
  resource :search, only: :show

  # M15: the sample workspace (owners only), added and removed whole; and
  # views through the API: adding one to a table, reading, changing and
  # deleting it, a board's columns, a calendar's rows, a view as CSV and a
  # form's public link.
  resource :demo, only: %i[ show create destroy ]
  namespace :api, defaults: { format: :json } do
    namespace :v1 do
      resources :tables, only: [] do
        resources :views, only: :create
      end
      resources :views, only: %i[ show destroy ] do
        scope module: :views do
          resources :rows, only: :index # #98: a view's rows, and its totals when asked
          resource :board, only: :show
          resource :calendar, only: :show
          resource :export, only: :show
          resource :form_link, only: %i[ create destroy ]
          resource :public_link, only: %i[ create destroy ] # #103
        end
      end
      patch "views/:id" => "views#update", as: nil
    end
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  root "home#show"
end
