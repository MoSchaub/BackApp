#!/bin/sh
# SPDX-FileCopyrightText: 2026 Moritz Schaub <moritz@pfaender.net>
#
# SPDX-License-Identifier: AGPL-3.0-or-later

# Xcode Cloud runs this script after cloning the repository, the name and folder are fixed.
#
# SQLiteData brings macros that Xcode only builds after someone has trusted them. Nobody can do that
# on Xcode Cloud, so the check is skipped there, like -skipMacroValidation does in the GitHub workflows.
# Don't run it on your own Mac: it would turn the check off for every project.

set -e

defaults write com.apple.dt.Xcode IDESkipMacroFingerprintValidation -bool YES
