# Starmap data

`stars.csv` is baked from the HYG v4.1 star catalog (`hygdata_v41.csv`), restricted to stars within 80 light-years of Sol. HYG is licensed CC BY-SA 4.0, so this derived file is shared under the same license: https://creativecommons.org/licenses/by-sa/4.0/ . HYG is a merge of Hipparcos, Yale Bright Star, Gliese and other catalogs.

`planets.csv` is baked from the NASA Exoplanet Archive planetary systems table (`ps_default.csv`). Please credit the archive and the original discovery papers when this data is shown in the game: https://exoplanetarchive.ipac.caltech.edu/

Rebuild with `tools/build_starmap_data.py`.

Generated planets and systems are not catalog data. They are invented for the game and marked as generated.
