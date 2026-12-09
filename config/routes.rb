Rails.application.routes.draw do
  root "home#index"

  resource :collection, only: :show            # /collection(.json)
  resources :collection_items, only: %i[index create update destroy] # ajout manuel de cartes
  resource :card_search, only: :show            # recherche Scryfall pour l'ajout manuel
  resource :import, only: :create               # upload du CSV ManaBox
  resource :sync, only: %i[show create]         # synchro Scryfall (statut / lancement)

  resources :profiles, only: :create do         # profils sans mot de passe
    post :switch, on: :member
  end

  resources :decks do
    post :generate, on: :collection             # génération / complétion par Claude
    post :improve, on: :collection              # échanges de cartes proposés par Claude
    post :analyze, on: :collection              # analyse détaillée par Claude
    post :duplicate, on: :member
  end

  get "up" => "rails/health#show", as: :rails_health_check
end
