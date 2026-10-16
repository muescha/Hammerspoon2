#!/bin/bash
# Workaround for a bug in the SwiftLint build tool plugin used by two of our
# dependencies. This is run as a Build pre-action of the "Development" and
# "Release" schemes.
#
# Symptom: with Xcode 27, every build of Hammerspoon 2 ends with
#
#     The following build commands failed:
#             Running SwiftLint for CodeEditTextView
#             Running SwiftLint for CodeEditSourceEditor
#     (2 failures)
#     Build Succeeded
#
# and the full build log (Report navigator, or the .xcactivitylog under
# DerivedData/Hammerspoon_2-*/Logs/Build) shows, for each package:
#
#     Done linting! Found 0 violations, 0 serious in 92 files.
#     The folder “Output” doesn’t exist.
#
# Cause: CodeEditTextView and CodeEditSourceEditor attach the "SwiftLint"
# build tool plugin from https://github.com/lukepistrol/SwiftLintPlugin
# (seen with 0.65.0). Its Plugins/SwiftLint/main.swift returns a
# .prebuildCommand with
#
#     outputFilesDirectory: workingDirectory.appending("Output")
#
# but never creates that directory, and swiftlint itself writes nothing there.
# After the command finishes, Xcode 27 lists the contents of
# outputFilesDirectory to collect generated files, and fails because the
# directory is missing. The failure first showed up with Xcode 27; the SwiftPM
# command line (`swift build`, which uses `try?` there) silently ignores it.
#
# The official plugin in realm/SwiftLint already creates the directory itself
# (https://github.com/realm/SwiftLint/pull/4758).
#
# Fix here: create the two Output directories before the build starts, so the
# plugin runs (and lints) normally. SwiftLint stays enabled; we deliberately
# do not set DISABLE_SWIFTLINT, since that would also silence SwiftLint if
# this project ever adopts it.
#
# Remove this script and the scheme pre-actions once SwiftLintPlugin creates
# the directory itself, or once the CodeEdit packages switch plugins.
# If package or target names change, update the list below; a missing entry
# just brings the "Running SwiftLint for ..." failure back.
set -euo pipefail

# OBJROOT is .../DerivedData/<project>/Build/Intermediates.noindex; it is only
# set when the pre-action is configured to "Provide build settings from" the
# "Hammerspoon 2" target.
: "${OBJROOT:?OBJROOT not set - check the scheme pre-action build settings source}"

plugin_dir="$OBJROOT/BuildToolPluginIntermediates"

# <package identity, lowercased>.output/<target>/<plugin name>/Output
for target_dir in \
    "codeedittextview.output/CodeEditTextView" \
    "codeeditsourceeditor.output/CodeEditSourceEditor"
do
    mkdir -p "$plugin_dir/$target_dir/SwiftLint/Output"
done
