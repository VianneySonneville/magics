namespace :magics do
  desc "Importe un export CSV ManaBox puis récupère les cartes sur Scryfall. Usage : bin/rails 'magics:import[chemin.csv]' (ou [chemin.csv,merge,profil])"
  task :import, %i[file mode profile] => :environment do |_, args|
    profile = args[:profile].present? ? Profile.find_by!(name: args[:profile]) : Profile.order(:id).first!
    abort "Usage : bin/rails 'magics:import[chemin/vers/export.csv]'" if args[:file].blank?
    stats = ManaboxImporter.new(File.read(args[:file]), profile: profile, mode: args[:mode] == "merge" ? :merge : :replace).call
    puts "CSV importé pour #{profile.name} : #{stats[:unique]} cartes uniques, #{stats[:total]} exemplaires."
    Rake::Task["magics:sync"].invoke
  end

  desc "Récupère sur Scryfall les cartes de la collection sans données (FORCE=1 pour tout re-télécharger)"
  task sync: :environment do
    r = ScryfallSync.new(force: ENV["FORCE"] == "1", log: ->(d, t) { print "\rScryfall : #{d}/#{t}" }).call
    puts "\nTerminé : #{r[:fetched]} cartes récupérées."
    puts "Introuvables : #{r[:not_found].join(', ')}" if r[:not_found].any?
  end

  desc "Récupère la version française des cartes (FORCE=1 pour tout refaire)"
  task translate: :environment do
    r = ScryfallFrench.new(force: ENV["FORCE"] == "1", on_progress: ->(d, t) { print "\rTraduction : #{d}/#{t}" }).call
    puts "\nTerminé : #{r[:translated]} cartes traduites sur #{r[:checked]} vérifiées."
  end
end
