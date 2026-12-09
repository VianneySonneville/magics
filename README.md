# Magics : deck builder MTG Arena

Application Rails locale pour :

- importer sa collection depuis un export CSV **ManaBox** ;
- récupérer automatiquement sur **Scryfall** les infos de chaque carte (coût, types, sous-types, rareté, texte, légalités, images) et les stocker en base SQLite ;
- construire des decks de 60 cartes avec statistiques en direct (types, couleurs, courbe de mana, terrains conseillés, sources de couleur, probabilités de main de départ) et filtres (couleurs, type, tribu, coût, rareté, nombre d'exemplaires disponibles, légalité) ;
- enregistrer ses decks (les cartes utilisées dans un deck ne sont plus « disponibles » pour les autres) et les exporter au format Arena ;
- **générer** un deck ou **compléter** un deck en cours avec Claude, à partir des cartes encore disponibles.

## Installation

```bash
bundle install
bin/rails db:prepare
```

### Générateur de decks : deux moteurs possibles

- **Claude Code** (par défaut, sans clé API) : l'appli lance `claude -p` en local et utilise ta connexion claude.ai
  (plan Team/Pro/Max). Il suffit que Claude Code soit installé et connecté.
- **API Anthropic** : si `ANTHROPIC_API_KEY` est défini dans `.env`, l'API est utilisée à la place.

Variables optionnelles dans `.env` : `DECK_GENERATOR_BACKEND=api|claude_code` pour forcer un moteur,
`CLAUDE_CODE_MODEL=opus` (modèle utilisé par Claude Code), `CLAUDE_CODE_BIN=/chemin/vers/claude`.

## Lancement

```bash
bin/rails server
```

Puis ouvrir http://localhost:3000.

## Profils

Plusieurs personnes peuvent partager l'application, sans mot de passe. Le menu en haut à droite affiche
« Connecté en tant que … » : il sert à changer de profil ou à en créer un. Chaque profil a sa propre
collection (CSV et cartes ajoutées à la main) et ses propres decks. Les données Scryfall des cartes sont partagées.
Le profil actif est mémorisé dans un cookie du navigateur.

## Importer sa collection

Le CSV est importé dans le profil actif.

1. Dans ManaBox : exporter la collection en CSV. Le fichier doit avoir la colonne `Scryfall ID`.
2. Sur la page d'accueil, choisir le fichier puis cliquer sur « Importer ». Les données Scryfall sont récupérées en arrière-plan, et une barre de progression s'affiche.

Ou en ligne de commande :

```bash
bin/rails "magics:import[/chemin/vers/export.csv]"         # remplace la collection
bin/rails "magics:import[/chemin/vers/export.csv,merge]"   # ajoute à la collection
bin/rails "magics:import[/chemin/vers/export.csv,replace,panda]"  # dans un profil précis (défaut : le premier)
FORCE=1 bin/rails magics:sync                              # re-télécharge toutes les données Scryfall
```

Les terrains de base sont ajoutés automatiquement et considérés comme illimités, comme sur Arena.

## Construire un deck

- **Clic** sur une carte : ajouter un exemplaire. **Clic droit** : retirer un exemplaire.
- Le badge `2/4` d'une carte indique les exemplaires disponibles sur les exemplaires possédés. Les exemplaires réservés par d'autres decks **validés** sont déduits.
- Case **« Deck validé »** : un deck validé réserve ses cartes, qui ne sont plus disponibles pour les autres decks
  ni pour Claude. Un deck en brouillon (par défaut) ne réserve rien. La validation est refusée si une carte est déjà
  réservée par un autre deck validé ; le deck reste alors en brouillon et le message liste les cartes en cause.
- Le deck est limité à 4 exemplaires par carte, sauf pour les terrains de base, et aux exemplaires disponibles.
- L'onglet **Stats** affiche :
  - la courbe de mana ;
  - le nombre de terrains conseillé : 24 pour un coût moyen de 3, ±1 par point d'écart ;
  - les sources de couleur nécessaires selon les tableaux de Frank Karsten ;
  - la probabilité d'avoir 2 à 4 terrains en main de départ.
- L'onglet **✦ Claude** génère un deck à partir de critères : couleurs, archétype, tribus, synergie, nombre de terrains, consignes libres.
  - « Générer un deck complet » remplace le contenu du deck.
  - « Compléter mon deck » garde les cartes déjà posées et complète jusqu'à 60.

  « Analyser mon deck » donne l'avis de Claude sur le deck :
  - une note sur 10, l'archétype et le plan de jeu ;
  - comment le jouer, ses synergies et ses combos (survoler une carte pour la voir) ;
  - ses forces et faiblesses, des alertes, le mulligan, les match-ups et des pistes d'amélioration.

  L'analyse est enregistrée avec le deck. Un bouton transforme ensuite ces pistes en échanges de cartes.

  « Générer ma version », visible sur un deck enregistré, ouvre un nouveau deck. Claude y reconstruit le deck à sa
  façon : mêmes couleurs, même synergie, et les cartes du deck d'origine restent utilisables.

  « Améliorer mon deck » envoie le deck et son diagnostic à Claude, qui propose des échanges (−2 X / +2 Y) avec
  les cartes disponibles ; chaque échange s'applique d'un clic.
- L'onglet **Stats** commence par un **diagnostic** selon l'archétype (déduit ou choisi) : coût moyen, terrains,
  jeux à 2 manas ou moins, cartes à 6+, menaces, retraits, pioche, accélération, sources de couleur.
  Les rôles (retrait, pioche…) sont détectés par expressions régulières sur le texte des cartes.

  Le résultat est vérifié côté serveur : noms existants, quantités disponibles, 4 exemplaires maximum, total de 60. Il est ensuite chargé dans le deck pour que tu le relises avant d'enregistrer.

## Organisation du code

| Fichier | Rôle |
|---|---|
| `app/services/manabox_importer.rb` | Lecture du CSV ManaBox, regroupement par Scryfall ID |
| `app/services/scryfall_client.rb` / `scryfall_sync.rb` | Appels Scryfall (`/cards/collection`, lots de 75) et stockage |
| `app/services/collection_index.rb` | Collection regroupée par nom, avec possédées / utilisées / disponibles |
| `app/services/claude_runner.rb` | Appel à Claude : API Anthropic ou Claude Code (`claude -p`), sortie JSON structurée |
| `app/services/deck_generator.rb` | Génération / complétion de deck et correction du résultat |
| `app/services/deck_improver.rb` | Propositions d'échanges de cartes, vérifiées |
| `app/services/deck_analyzer.rb` | Analyse détaillée d'un deck (synergies, combos, conseils) |
| `app/controllers/profiles_controller.rb` | Création de profil et bascule (cookie `profile_id`) |
| `app/javascript/controllers/deck_builder_controller.js` | Constructeur : filtres, deck et statistiques dans le navigateur |

Les règles de construction données à Claude (terrains par archétype, sources de couleur) s'inspirent des skills
[mtg-master](https://github.com/m-sahin/mtg-master) (MIT) et [mtg-skills](https://github.com/dan-blanchard/mtg-skills) (0BSD).
