Rails.application.routes.draw do
  root "conversations#index"
  resources :groups, except: :show
  resources :projects, except: %i[index show]
  get "directories" => "directories#index", as: :directories
  resources :conversations, only: %i[index new create show] do
    post :stop, on: :member
    resources :messages, only: :create
  end
  get "up" => "rails/health#show", as: :rails_health_check
end
