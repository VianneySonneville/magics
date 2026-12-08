class SyncsController < ApplicationController
  def show
    render json: ScryfallSync.status
  end

  def create
    ScryfallSyncJob.perform_later(params[:force] == "1") unless ScryfallSync.status[:running]
    redirect_to root_path, notice: "Synchronisation Scryfall lancée."
  end
end
