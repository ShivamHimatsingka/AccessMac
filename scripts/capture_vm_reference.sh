#!/bin/bash
# Captures the screen of the Parallels "Windows 11" VM so real Microsoft Access can be used as a visual reference.
# Prerequisite (needs the user's own Microsoft licence/sign-in; cannot be automated): install Microsoft Access in the VM.
#   usage: scripts/capture_vm_reference.sh name   -> docs/reference/<name>.png
set -euo pipefail
VM="${VM_NAME:-Windows 11}"
mkdir -p "$(dirname "$0")/../docs/reference"
prlctl list -a | grep -q running || prlctl start "$VM"
prlctl capture "$VM" --file "$(dirname "$0")/../docs/reference/${1:?name}.png"
echo "saved docs/reference/$1.png"
