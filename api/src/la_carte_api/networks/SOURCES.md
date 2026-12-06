# Bundled metro networks: sources

Built by `api/scripts/build_networks.py` from official open data (spec 039). The bundle as a
whole is published under ODbL 1.0 (see `LICENSE.md`); Licence Ouverte 2.0 data is merged into it.
Not used: the IDFM GTFS and the Lyon GTFS (Licence Mobilités, not ODbL-compatible).

## paris-metro

- City: Paris; licence of the file: ODbL 1.0
- Attribution: "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)"
- Built: 2026-12-02; 16 lines, 321 stations

| Dataset | URL | Source updated |
|---|---|---|
| Stations: emplacement-des-gares-idf (Licence Ouverte 2.0) | <https://data.iledefrance-mobilites.fr/explore/dataset/emplacement-des-gares-idf/> | 2026-10-21 |
| Shapes: traces-des-lignes-de-transport-en-commun-idfm (ODbL) | <https://data.iledefrance-mobilites.fr/explore/dataset/traces-des-lignes-de-transport-en-commun-idfm/> | 2026-12-02 |
| Colours: referentiel-des-lignes (ODbL) | <https://data.iledefrance-mobilites.fr/explore/dataset/referentiel-des-lignes/> | 2026-12-02 |

Renamed from the source, checked against English Wikipedia's Paris Métro line pages (RATP-style separators):

| Source | Name |
|---|---|
| Alma-Marceau | Alma–Marceau |
| Aubervilliers Pantin - Quatre Chemins | Aubervilliers–Pantin–Quatre Chemins |
| Aéroport d’Orly | Aéroport d'Orly |
| Bagneux - Lucie Aubrac | Bagneux–Lucie Aubrac |
| Barbès-Rochechouart | Barbès–Rochechouart |
| Bobigny Pablo Picasso | Bobigny–Pablo Picasso |
| Bobigny-Pantin - Raymond Queneau | Bobigny–Pantin–Raymond Queneau |
| Boulogne - Jean Jaurès | Boulogne–Jean Jaurès |
| Boulogne - Pont de Saint-Cloud | Boulogne–Pont de Saint-Cloud |
| Bréguet-Sabin | Bréguet–Sabin |
| Buttes-Chaumont | Buttes Chaumont |
| Censier-Daubenton | Censier–Daubenton |
| Champs-Élysées – Clemenceau | Champs-Élysées–Clemenceau |
| Charenton-Écoles | Charenton–Écoles |
| Charles De Gaulle-Étoile | Charles de Gaulle–Étoile |
| Chaussée d'Antin - La Fayette | Chaussée d'Antin–La Fayette |
| Châtillon-Montrouge | Châtillon–Montrouge |
| Cluny-La Sorbonne | Cluny–La Sorbonne |
| Créteil - Pointe du Lac | Créteil–Pointe du Lac |
| Créteil-Université | Créteil–Université |
| Créteil–L’Échat | Créteil–L'Échat |
| Esplanade de la Défense | Esplanade de La Défense |
| Faidherbe Chaligny | Faidherbe–Chaligny |
| Havre-Caumartin | Havre–Caumartin |
| Javel - André Citroën | Javel–André Citroën |
| La Courneuve 8 Mai 1945 | La Courneuve–8 mai 1945 |
| La Motte Picquet-Grenelle | La Motte-Picquet–Grenelle |
| La Tour Maubourg | La Tour-Maubourg |
| Lamarck-Caulaincourt | Lamarck–Caulaincourt |
| Le Kremlin-Bicêtre | Le Kremlin–Bicêtre |
| Ledru Rollin | Ledru-Rollin |
| Les Courtilles | Asnières–Gennevilliers–Les Courtilles |
| Louvre-Rivoli | Louvre–Rivoli |
| L’Haÿ-les-Roses | L'Haÿ-les-Roses |
| Maisons-Alfort-Les Juilliottes | Maisons-Alfort–Les Juilliottes |
| Maisons-Alfort-Stade | Maisons-Alfort–Stade |
| Malakoff - Plateau de Vanves | Malakoff–Plateau de Vanves |
| Malakoff - Rue Étienne Dolet | Malakoff–Rue Étienne Dolet |
| Marcadet-Poissonniers | Marcadet–Poissonniers |
| Maubert-Mutualité | Maubert–Mutualité |
| Michel Ange-Auteuil | Michel-Ange–Auteuil |
| Michel Ange-Molitor | Michel-Ange–Molitor |
| Montparnasse-Bienvenüe | Montparnasse–Bienvenüe |
| Montreuil - Hôpital | Montreuil–Hôpital |
| Palais Royal - Musée du Louvre | Palais Royal–Musée du Louvre |
| Pont de Levallois | Pont de Levallois–Bécon |
| Pré Saint-Gervais | Pré-Saint-Gervais |
| Quatre Septembre | Quatre-Septembre |
| Reuilly-Diderot | Reuilly–Diderot |
| Richard Lenoir | Richard-Lenoir |
| Richelieu-Drouot | Richelieu–Drouot |
| Romainville - Carnot | Romainville–Carnot |
| Rosny-Bois-Perrier | Rosny–Bois-Perrier |
| Réaumur Sébastopol | Réaumur–Sébastopol |
| Saint-Denis - Porte de Paris | Saint-Denis–Porte de Paris |
| Saint-Denis - Université | Saint-Denis-Université |
| Saint-Denis Pleyel | Saint-Denis–Pleyel |
| Saint-Sébastien-Froissart | Saint-Sébastien–Froissart |
| Strasbourg-Saint-Denis | Strasbourg–Saint-Denis |
| Sully-Morland | Sully–Morland |
| Sèvres-Babylone | Sèvres–Babylone |
| Sèvres-Lecourbe | Sèvres–Lecourbe |
| Thiais - Orly | Thiais–Orly |
| Trinité d'Estienne d'Orves | Trinité–d'Estienne d'Orves |
| Villejuif - Gustave Roussy | Villejuif–Gustave Roussy |
| Villejuif - Louis Aragon | Villejuif–Louis Aragon |
| Villejuif - Léo Lagrange | Villejuif–Léo Lagrange |
| Villejuif Paul Vaillant-Couturier | Villejuif–Paul Vaillant-Couturier |

## paris-metro.basemap (spec 049)

- What: the base map and track shapes of Paris's map cards: water, parks, major roads (no names),
  30 curated landmarks (English names written in the builder, positions from OSM) and per (line,
  station pair) the polyline of the line's OSM track between the two stations
- Licence: ODbL 1.0; credit "© OpenStreetMap contributors" (the app shows "© OpenStreetMap · IDFM"
  on every map and the full notice in the Study menu)
- Source: OpenStreetMap, Geofabrik extract `ile-de-france-261205.osm.pbf`
  (<https://download.geofabrik.de/europe/france/ile-de-france.html>), data as of 2026-12-05
- Built: 2026-12-06 by `api/scripts/build_basemap.py <ssd>/osm/ile-de-france-261205.osm.pbf`
  (the extract is not committed); 391/391 station pairs matched to a track (100 %)

| Layer | OSM features | Kept |
|---|---|---|
| water | `natural=water`, `waterway=riverbank` (areas) | ≥ 0.5 ha |
| parks | `leisure=park`, `leisure=garden`, `landuse=cemetery` (areas) | ≥ 3 ha |
| roads | `highway=motorway`, `trunk`, `primary` (centrelines, merged) | ≥ 100 m |
| places | the object named as listed in the builder (`PLACES`), nearest its hint | position only |
| tracks | ways of the `route=subway` relations whose `ref` is the line | geometry only |

Everything is cut to 2.85 km around each station (the largest window plus its fade band) and
simplified to ~5 m. No other OSM name or transit feature (stations, platforms, route names) is used.

## lyon-metro

- City: Lyon; licence of the file: Licence Ouverte 2.0
- Attribution: "Contains data from SYTRAL Mobilités / data.grandlyon.com (Licence Ouverte 2.0)"
- Built: 2026-12-02; 4 lines, 42 stations

| Dataset | URL | Source updated |
|---|---|---|
| Lines: tcl_sytral.tcllignemf_2_0_0 (Licence Ouverte 2.0) | <https://www.data.gouv.fr/datasets/lignes-de-metro-et-funiculaire-du-reseau-transports-en-commun-lyonnais> | 2026-12-02 |
| Stops: tcl_sytral.tclarret (Licence Ouverte 2.0) | <https://www.data.gouv.fr/datasets/points-darret-du-reseau-transports-en-commun-lyonnais> | 2026-12-02 |

Renamed from the source, checked against French Wikipedia (Saint-Genis-Laval: its Ligne B du métro de Lyon page):

| Source | Name |
|---|---|
| Gare de Vaise-G.Collomb | Gare de Vaise - Gérard Collomb |
| Hôtel de Ville L. Pradel | Hôtel de Ville - Louis Pradel |
| Gare Part-Dieu V.Merle | Gare Part-Dieu - Vivier Merle |
| Vieux Lyon Cat. St-Jean | Vieux Lyon - Cathédrale Saint-Jean |
| St-Genis-Laval Hôp. Sud | Saint-Genis-Laval Hôpital Lyon Sud |

## marseille-metro

- City: Marseille; licence of the file: Licence Ouverte 2.0
- Attribution: "Contains data from Métropole Aix-Marseille-Provence / RTM (Licence Ouverte 2.0)"
- Built: 2026-12-02; 2 lines, 29 stations

| Dataset | URL | Source updated |
|---|---|---|
| GTFS RTM (Licence Ouverte 2.0) | <https://transport.data.gouv.fr/datasets/reseaux-de-transports-en-commun-de-la-metropole-daix-marseille-provence-et-des-bouches-du-rhone> | 2026-11-26 |

## lille-metro

- City: Lille; licence of the file: Licence Ouverte 2.0
- Attribution: "Contains data from Métropole Européenne de Lille / Ilévia (Licence Ouverte 2.0)"
- Built: 2026-12-02; 2 lines, 60 stations

| Dataset | URL | Source updated |
|---|---|---|
| Ilévia GTFS (Licence Ouverte 2.0) | <https://transport.data.gouv.fr/datasets/ilevia-localisation-des-arrets-bus-metro-et-tram-gtfs> | 2026-11-27 |

Renamed from the source:

| Source | Name |
|---|---|
| Chu - Eurasanté | CHU - Eurasanté |
| Chu - Centre O. Lambret | CHU - Centre Oscar Lambret |
| Cité Scientifique Pr. Gabillard | Cité Scientifique Professeur Gabillard |

## toulouse-metro

- City: Toulouse; licence of the file: ODbL 1.0
- Attribution: "Contains data from Tisséo (ODbL)"
- Built: 2026-12-02; 2 lines, 37 stations

| Dataset | URL | Source updated |
|---|---|---|
| Tisséo GTFS (ODbL) | <https://transport.data.gouv.fr/datasets/tisseo-reseau-transport-urbain-toulousain> | 2026-12-01 |

Renamed from the source:

| Source | Name |
|---|---|
| St-Michel - Marcel Langer | Saint-Michel - Marcel Langer |

## rennes-metro

- City: Rennes; licence of the file: ODbL 1.0
- Attribution: "Contains data from STAR / Rennes Métropole (ODbL)"
- Built: 2026-12-02; 2 lines, 28 stations

| Dataset | URL | Source updated |
|---|---|---|
| STAR GTFS, version en cours (ODbL) | <https://transport.data.gouv.fr/datasets/versions-des-horaires-theoriques-des-lignes-de-bus-et-de-metro-du-reseau-star-dans-les-formats-gtfs-et-netex-ainsi-que-les-urls-dacces-au-gtfs-rt-1> | 2026-11-30 |
