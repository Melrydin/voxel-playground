#!/usr/bin/env bash
# Publishes the freshly built native binaries into the addon, where they are committed and
# shipped: SCons keeps building into the git-ignored /native/bin/, from where they are copied.
# Run after `scons -C native platform=linux target=template_debug|template_release`.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p addons/voxel_playground/voxel/native/bin
cp native/bin/voxel_native.gdextension.cfg addons/voxel_playground/voxel/native/bin/voxel_native.gdextension
cp native/bin/*.so addons/voxel_playground/voxel/native/bin/
echo "published native/bin/* -> addons/voxel_playground/voxel/native/bin/"
