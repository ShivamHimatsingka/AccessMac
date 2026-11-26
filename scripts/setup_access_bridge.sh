#!/bin/bash
# Builds tools/AccessBridge.jar (Access .mdb/.accdb read/write via the open-source Jackcess library, Apache-2.0).
# Requires a JDK:  brew install openjdk
set -euo pipefail
cd "$(dirname "$0")/../tools"
JAVAC=$(ls /opt/homebrew/opt/openjdk/bin/javac /usr/local/opt/openjdk/bin/javac 2>/dev/null | head -1 || true)
[ -z "$JAVAC" ] && JAVAC=$(command -v javac)
mkdir -p lib build
M=https://repo1.maven.org/maven2
for u in com/healthmarketscience/jackcess/jackcess/4.0.8/jackcess-4.0.8.jar org/apache/commons/commons-lang3/3.17.0/commons-lang3-3.17.0.jar commons-logging/commons-logging/1.3.4/commons-logging-1.3.4.jar; do
  f=lib/$(basename $u); [ -f "$f" ] || curl -sSfL -o "$f" "$M/$u"
done
"$JAVAC" --release 17 -cp "lib/*" -d build src/AccessBridge.java
printf 'Main-Class: AccessBridge\nClass-Path: lib/jackcess-4.0.8.jar lib/commons-lang3-3.17.0.jar lib/commons-logging-1.3.4.jar\n' > build/manifest.txt
"$(dirname "$JAVAC")/jar" cfm AccessBridge.jar build/manifest.txt -C build .
echo "Built tools/AccessBridge.jar"
