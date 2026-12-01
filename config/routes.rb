Rails.application.routes.draw do
  root "conversations#index"

  # SPEC 003: ordering, collapsing, archiving
  concern :organizable do
    collection { patch :reorder }
    member do
      patch :archive
      patch :unarchive
      patch :collapse
    end
  end

  resources :groups, except: :show, concerns: :organizable
  resources :projects, except: :index, concerns: :organizable
  get "directories" => "directories#index", as: :directories
  get "archive" => "archive#index", as: :archive
  get "providers/:key/models" => "providers#models", as: :provider_models
  resources :cli_providers, only: %i[index update], path: "clis" # SPEC 013

  resources :conversations, only: %i[index new create show update destroy] do
    member do
      post :stop
      post :analyze
      post :invite, to: "invites#create"
      patch :archive
      patch :unarchive
    end
    resources :messages, only: :create
    resources :participants, only: %i[create update destroy]
    resources :pins, only: %i[create destroy] do
      collection { patch :reorder }
    end
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
