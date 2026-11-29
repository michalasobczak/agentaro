Rails.application.routes.draw do
  root "conversations#index"
  resources :groups, except: :show
  resources :projects, except: %i[index show]
  resources :conversations, only: %i[index new create show] do
    resources :messages, only: :create
  end
  get "up" => "rails/health#show", as: :rails_health_check
end
