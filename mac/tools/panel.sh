#!/bin/zsh
# Shows how fast a device's screen really refreshes while LLDX is extending to it.
# Usage: tools/panel.sh NAME [SERIAL]   (NAME as macOS shows the display, e.g. I2501)
cd "${0:A:h}/.."; S=${2:-$(adb devices | awk '$2=="device"{print $1; exit}')}
A(){ adb -s $S shell "$@" </dev/null | tr -d '\r'; }
build/selftest motion $1 9 & M=$!; sleep 3
for i in 1 2; do
  L=$(A dumpsys SurfaceFlinger --list | grep -i "SurfaceView.*cabledisplay.*BLAST" | tail -1 | sed -E 's/^RequestedLayerState\{//; s/ parentId=.*//; s/\}$//')
  # Frames sharing a timestamp landed in the same refresh, so only the last was visible: count each time once.
  A "dumpsys SurfaceFlinger --latency '$L'" | awk 'NR>1 && $2>0 && $2<9e18{print $2}' | sort -nu | awk 'NR==1{a=$1}{b=$1;n++}END{if(n>1)printf "%.0f different pictures shown per second\n",(n-1)/((b-a)/1e9); else print "no pictures"}'
  sleep 2
done; A dumpsys display | grep -m1 -oE 'mActiveRenderFrameRate=[0-9.]+'; wait $M
