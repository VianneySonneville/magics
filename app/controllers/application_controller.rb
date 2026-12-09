class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  helper_method :current_profile

  private

  # Profil actif (sans mot de passe), mémorisé dans un cookie. À défaut : le premier profil, créé si besoin.
  def current_profile
    @current_profile ||= Profile.find_by(id: cookies[:profile_id]) ||
                         Profile.order(:id).first ||
                         Profile.create!(name: "ecto")
  end
end
