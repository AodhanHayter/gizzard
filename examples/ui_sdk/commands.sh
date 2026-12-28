#!/bin/sh
# The commands that the guide shows. Not meant to be run as a whole.

# region: add
mix deps.get
mix gizzard_ui.add select combobox dialog
# endregion

# region: install
(cd assets && npm install --save-exact @ui-sdk/solid @ui-sdk/core)
# endregion

# region: skill
npx skills@latest add vercel-labs/ui --skill ui-sdk
# endregion
