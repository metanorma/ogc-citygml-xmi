source "https://rubygems.org"

# Supported toolchain: the one the official metanorma/metanorma image ships.
# metanorma-cli is its versioned entry point (image /setup/Gemfile pins "= 1.19.2")
# and its gemspec selects the metanorma 2.5.x line. plugin-lutaml is capped at the
# image's version because >= 0.7.112 requires metanorma ~> 3.0.1, whose only
# compatible metanorma-cli is 1.18.3 -- that cli calls Relaton::Cli in
# `site generate` without requiring it (NameError at the collection stage).
gem "metanorma-cli", "= 1.19.2"
gem "metanorma-plugin-lutaml", "= 0.7.108"
gem "ea"
gem "sassc-embedded"   # metanorma-ogc ships only .scss; the OGC .doc output compiles SCSS live
