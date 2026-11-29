Rails.application.routes.draw do
  root "conversations#index"

  # SPEC 003: kolejnosc, zwijanie, archiwizacja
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

  resources :conversations, only: %i[index new create show update destroy] do
    member do
      post :stop
      patch :archive
      patch :unarchive
    end
    resources :messages, only: :create
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
