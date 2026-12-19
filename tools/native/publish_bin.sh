#!/usr/bin/env bash
# Publish the generic mesher and the demo terrain library to their respective projects.
# Run after `scons -C native platform=linux target=template_debug|template_release`.
set -euo pipefail
cd "$(dirname "$0")/../.."
mkdir -p addons/voxel-mesher/voxel/native/bin demo/native/bin
cp native/bin/voxel_native.gdextension.cfg native/bin/libvoxel_native.*.so addons/voxel-mesher/voxel/native/bin/
cp native/bin/liboverworld.*.so demo/native/bin/
echo "Published voxel mesher and demo terrain libraries"
