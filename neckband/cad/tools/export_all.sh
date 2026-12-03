#!/usr/bin/env bash
# Export every printable part to STL and render preview images.
# Usage: cad/tools/export_all.sh   (needs OpenSCAD on your PATH)
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p stl renders
for p in band size_gauge camera_pod camera_pod_lid battery_pod battery_pod_lid; do
  echo "exporting $p"
  openscad -q -D "part=\"$p\"" -o "stl/$p.stl" neckband.scad
done
# Preview renders (xvfb-run is only needed on a headless Linux box)
RUN=""; command -v xvfb-run >/dev/null && RUN="xvfb-run -a"
$RUN openscad -q -D 'part="assembly"' --render --colorscheme=Tomorrow \
  --camera=0,40,0,55,0,25,520 --imgsize=1400,1000 -o renders/assembly_top.png neckband.scad
$RUN openscad -q -D 'part="assembly"' --render --colorscheme=Tomorrow \
  --camera=0,40,0,70,0,200,420 --imgsize=1400,1000 -o renders/assembly_front.png neckband.scad
$RUN openscad -q -D 'part="camera_pod"' --render --colorscheme=Tomorrow \
  --camera=0,20,10,55,0,215,110 --imgsize=1000,800 -o renders/camera_pod.png neckband.scad
$RUN openscad -q -D 'part="battery_pod"' --render --colorscheme=Tomorrow \
  --camera=0,25,5,55,0,215,130 --imgsize=1000,800 -o renders/battery_pod.png neckband.scad
echo done
