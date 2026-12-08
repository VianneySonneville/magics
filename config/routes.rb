Rails.application.routes.draw do
  root "home#index"

  resource :collection, only: :show            # /collection(.json)
  resource :import, only: :create               # upload du CSV ManaBox
  resource :sync, only: %i[show create]         # synchro Scryfall (statut / lancement)

  resources :decks do
    post :generate, on: :collection             # génération / complétion par Claude
    post :improve, on: :collection              # échanges de cartes proposés par Claude
    post :duplicate, on: :member
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
