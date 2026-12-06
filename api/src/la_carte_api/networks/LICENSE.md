# Licence of the bundled metro networks

The network files (`<slug>.json`) in this folder together form a database derived from official open data of
French public transport authorities and operators (Île-de-France Mobilités, SYTRAL Mobilités /
data.grandlyon.com, Métropole Aix-Marseille-Provence / RTM, Métropole Européenne de Lille /
Ilévia, Tisséo, STAR / Rennes Métropole). Each file's `source` and `attribution` fields, and
`SOURCES.md`, name the datasets used.

This derived database is published in this public repository and is made available under the
**Open Database License (ODbL) 1.0**: <https://opendatacommons.org/licenses/odbl/1-0/>. Any rights
in individual contents of the database are licensed under the Database Contents License:
<https://opendatacommons.org/licenses/dbcl/1-0/>.

Some of the source data is under the ODbL 1.0 (Île-de-France Mobilités shapes and line colours,
Tisséo, STAR); the rest is under the French **Licence Ouverte / Open Licence 2.0** (Etalab,
<https://www.etalab.gouv.fr/licence-ouverte-open-licence/>), which allows it to be merged into an
ODbL database as long as its source is credited.

The `*.basemap.json` files (spec 049: water, parks, roads, landmark positions and track shapes
of the station maps) are derived from **OpenStreetMap** data, © OpenStreetMap contributors,
available under the ODbL 1.0 (<https://www.openstreetmap.org/copyright>); they are published
here under the ODbL 1.0 too, and `SOURCES.md` names the extract and how it was built
(`api/scripts/build_basemap.py`). Credit them as "© OpenStreetMap contributors".

If you reuse or adapt this data you must credit the sources (the `attribution` text of each
network, e.g. "Contains data from Île-de-France Mobilités (ODbL, Licence Ouverte 2.0)") and keep
any database you derive from it and publish under the ODbL 1.0.

The rest of this repository is under its own licence; this notice covers only this folder's data.
