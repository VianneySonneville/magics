class CollectionsController < ApplicationController
  # JSON utilisé par le constructeur de deck : toute la collection regroupée par nom,
  # avec la disponibilité calculée hors du deck en cours d'édition.
  def show
    respond_to do |format|
      format.html
      format.json { render json: CollectionIndex.new(profile: current_profile, exclude_deck_id: params[:exclude_deck]).as_json }
    end
  end
end
