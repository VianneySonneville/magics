class ImportsController < ApplicationController
  def create
    file = params[:file]
    return redirect_to(root_path, alert: "Choisis un fichier CSV.") unless file

    stats = ManaboxImporter.new(file.read, profile: current_profile, mode: params[:mode] == "merge" ? :merge : :replace).call
    ScryfallSyncJob.perform_later(false)
    redirect_to root_path, notice: "CSV importé pour #{current_profile.name} : #{stats[:unique]} cartes uniques, #{stats[:total]} exemplaires. " \
                                   "Récupération des données Scryfall en cours…"
  rescue ManaboxImporter::Error, CSV::MalformedCSVError => e
    redirect_to root_path, alert: "Import impossible : #{e.message}"
  end
end
