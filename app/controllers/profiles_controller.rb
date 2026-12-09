# Profils sans mot de passe : « Connecté en tant que … » et bascule d'un profil à l'autre.
class ProfilesController < ApplicationController
  def create
    profile = Profile.new(name: params.require(:profile)[:name])
    if profile.save
      remember(profile)
      redirect_to root_path, notice: "Profil « #{profile.name} » créé : importe sa collection ou ajoute ses cartes."
    else
      redirect_back fallback_location: root_path, alert: "Profil impossible : #{profile.errors.full_messages.to_sentence}"
    end
  end

  # POST /profiles/:id/switch
  def switch
    profile = Profile.find(params[:id])
    remember(profile)
    redirect_to root_path, notice: "Connecté en tant que #{profile.name}."
  end

  private

  def remember(profile)
    cookies.permanent[:profile_id] = profile.id
  end
end
