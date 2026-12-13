#!/usr/bin/env bash
#
# Regenerate xmi-qea-export/ from the canonical CityGML 3.0 model
# (model/CityGML_3.0.qea) with Sparx Enterprise Architect's own XMI export,
# driven through EA's COM automation interface (tools/export-xmi-from-qea.vbs)
# under CrossOver.
#
# Scripted form of the manual procedure in README.adoc, "Exporting the CityGML
# EA model to XMI with diagrams" (Publish > Export XML for Current Package):
#
#   XML type              UML 2.4.1 (XMI 2.4.2)                XMIType      = 18 (xmiEA242)
#   Export Diagrams       on                                   DiagramXML   = 1
#   Format XML Output     on                                   FormatXML    = 1
#   Diagram Images        Metafile (EMF)                       DiagramImage = 0
#   DTD                   off (the previous export has none)   UseDTD       = 0
#
# The image-map coordinates EA writes into the XMI belong to the EMF images,
# so the XMI is taken from the EMF pass. Enterprise Architect 16 writes one
# image format per export, therefore a second pass with PNG (DiagramImage = 3)
# is made to obtain the PNG twins the previous export folder also carried.
#
# Properties:
#   * The committed .qea is never opened in place: EA works on a scratch copy.
#   * The XMI is exactly what EA writes; nothing is edited, re-encoded or
#     otherwise post-processed.
#   * No interactive input. Each pass must be confirmed by EA ("EXPORT_OK")
#     and the XMI must be well-formed; output is installed only afterwards.
#   * Re-runnable: xmi-qea-export/citygml-3.0.xmi is overwritten and
#     xmi-qea-export/Images/ is replaced, so images of an earlier run that are
#     no longer exported disappear. Nothing outside xmi-qea-export/ is changed.
#
# Requirements: CrossOver with a bottle holding Enterprise Architect 16.1
# (EA registered as the "EA.Repository" COM server), python3, rsync.
#
# Usage: tools/export-xmi-from-qea.sh
# Environment overrides: QEA PACKAGE_NAME OUT_DIR OUT_NAME XMI_TYPE
#   DIAGRAM_XML DIAGRAM_IMAGE FORMAT_XML USE_DTD WINE BOTTLE STAGE TIMEOUT

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT_DIR="$REPO_ROOT/tools"

QEA="${QEA:-$REPO_ROOT/model/CityGML_3.0.qea}"
PACKAGE_NAME="${PACKAGE_NAME:-CityGML}"
OUT_DIR="${OUT_DIR:-$REPO_ROOT/xmi-qea-export}"
OUT_NAME="${OUT_NAME:-citygml-3.0.xmi}"

XMI_TYPE="${XMI_TYPE:-18}"          # EnumXMIType.xmiEA242 = UML 2.4.1 / XMI 2.4.2
DIAGRAM_XML="${DIAGRAM_XML:-1}"     # 1 = export diagrams
DIAGRAM_IMAGE="${DIAGRAM_IMAGE:-0}" # 0 = EMF
FORMAT_XML="${FORMAT_XML:-1}"       # 1 = format the XML output
USE_DTD="${USE_DTD:-0}"             # 0 = no DTD declaration
PNG_IMAGE=3                         # DiagramImage value for PNG

WINE="${WINE:-/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine}"
BOTTLE="${BOTTLE:-Enterprise Architect 16.x}"
# Scratch directory. It must be reachable from inside the bottle: /tmp on
# macOS is Z:\tmp there (drive Z: is the root of the macOS file system).
STAGE="${STAGE:-/tmp/citygml-xmi-export}"
TIMEOUT="${TIMEOUT:-900}"           # seconds per pass; a stuck EA would block forever

fail() { echo "export-xmi-from-qea: $*" >&2; exit 1; }

winpath() { printf 'Z:%s' "${1//\//\\}"; }

# EA instances left behind by an earlier run (each is listed with what it holds).
# The match is on the exact argument vector of the Windows process: a pattern
# search would also hit any shell whose command line merely mentions EA.exe.
ea_instances() {
    ps -axo pid=,command= | awk '$2 == "C:\\Program" && $3 == "Files\\Sparx" && $4 == "Systems\\EA\\EA.exe" {print $1}'
}
report_ea_instances() {
    local pid
    for pid in $(ea_instances); do
        echo "note:        EA.exe pid $pid is running in the bottle$(lsof -p "$pid" 2>/dev/null | awk '$5=="REG" && $NF ~ /\.(qea|eap|feap|qeax)$/ {printf ", holding %s", $NF; exit}')"
    done
}

case "$STAGE" in
    /tmp/*|/private/tmp/*) ;;
    *) fail "STAGE must be a directory under /tmp (got: $STAGE)" ;;
esac

[ -f "$QEA" ] || fail "model not found: $QEA"
[ -x "$WINE" ] || fail "CrossOver wine launcher not found or not executable: $WINE"
[ -f "$SCRIPT_DIR/export-xmi-from-qea.vbs" ] || fail "companion script missing"
command -v python3 >/dev/null || fail "python3 is required"
command -v rsync >/dev/null || fail "rsync is required"

# Scratch copy: EA never touches the committed model.
rm -rf "$STAGE"
mkdir -p "$STAGE/out" "$STAGE/out-png"
cp "$QEA" "$STAGE/model.qea"

echo "model:       $QEA"
echo "package:     $PACKAGE_NAME"
echo "options:     XMIType=$XMI_TYPE DiagramXML=$DIAGRAM_XML FormatXML=$FORMAT_XML UseDTD=$USE_DTD (images: EMF then PNG)"
echo "scratch:     $STAGE"
report_ea_instances

run_with_timeout() {
    local secs=$1; shift
    local pid rc=0 killer
    "$@" &
    pid=$!
    ( sleep "$secs" && kill -TERM "$pid" 2>/dev/null ) >/dev/null 2>&1 &
    killer=$!
    wait "$pid" || rc=$?
    kill -TERM "$killer" 2>/dev/null || true
    wait "$killer" 2>/dev/null || true
    return "$rc"
}

# export_xmi <DiagramImage> <scratch output directory> <log file>
# The VBScript confirms success with an "EXPORT_OK" line: an unhandled script
# error is silent under CrossOver and still exits 0, so the exit code alone
# proves nothing.
export_xmi() {
    local image="$1" dir="$2" log="$3" rc=0
    echo "--- EA export pass: DiagramImage=$image ---"
    run_with_timeout "$TIMEOUT" \
        "$WINE" --bottle "$BOTTLE" cscript.exe //Nologo \
        "$(winpath "$SCRIPT_DIR/export-xmi-from-qea.vbs")" \
        "$(winpath "$STAGE/model.qea")" \
        "$PACKAGE_NAME" \
        "$(winpath "$dir/$OUT_NAME")" \
        "$XMI_TYPE" "$DIAGRAM_XML" "$image" "$FORMAT_XML" "$USE_DTD" \
        > "$log" 2>&1 || rc=$?
    grep -v "Using a 32-bit prefix in Wow64 mode" "$log" || true
    if [ "$rc" -eq 143 ]; then
        fail "Enterprise Architect did not finish within ${TIMEOUT}s (an EA.exe may be stuck on a dialog)"
    elif [ "$rc" -ne 0 ]; then
        fail "export failed with exit code $rc"
    fi
    grep -q "^EXPORT_OK " "$log" || fail "Enterprise Architect did not confirm the export (no EXPORT_OK line)"
    [ -s "$dir/$OUT_NAME" ] || fail "EA wrote no file: $dir/$OUT_NAME"
}

export_xmi "$DIAGRAM_IMAGE" "$STAGE/out" "$STAGE/export.log"
export_xmi "$PNG_IMAGE" "$STAGE/out-png" "$STAGE/export-png.log"
report_ea_instances

python3 - "$STAGE/out/$OUT_NAME" <<'EOF' || fail "the exported file is not a usable XMI export"
import sys
import xml.etree.ElementTree as ET

path = sys.argv[1]
root = ET.parse(path).getroot()
local = lambda element: element.tag.rsplit("}", 1)[-1]
if local(root) != "XMI" or not root.tag.startswith("{"):
    sys.exit("root element is not XMI: %s" % root.tag)
XMI = root.tag[:root.tag.index("}") + 1]           # "{XMI namespace}"
model = next((c for c in root if local(c) == "Model"), None)
if model is None:
    sys.exit("no UML Model element")
UML = model.tag[:model.tag.index("}") + 1] if model.tag.startswith("{") else ""

doc = root.find(XMI + "Documentation")
exported = []
# Summary of what EA wrote: UML content, and the Enterprise Architect extension
# (connectors, documentation, stereotypes, diagrams) the model tooling reads.
summary = dict.fromkeys(
    ("package", "packagedElement", "ownedAttribute", "ownedLiteral",
     "connector", "attribute", "diagram", "documented"), 0)


def walk(element, parent_tag):
    tag = local(element)
    if tag == "packagedElement":
        summary["packagedElement"] += 1
        if element.get(XMI + "type") == "uml:Package":
            summary["package"] += 1
            if parent_tag == "Model":
                exported.append("%s (%s)" % (element.get("name"), element.get(XMI + "id")))
    elif tag in ("ownedAttribute", "ownedLiteral"):
        summary[tag] += 1
    elif parent_tag in ("connectors", "attributes", "diagrams") and tag == parent_tag[:-1]:
        summary[tag] += 1
    properties = element.find("properties")
    if properties is not None and (properties.get("documentation") or "").strip():
        summary["documented"] += 1
    for child in element:
        walk(child, tag)


walk(root, None)
print("export:      exporter %s %s (EA build %s); UML namespace %s" % (
    doc.get("exporter"), doc.get("exporterVersion"), doc.get("exporterID"), UML))
print("             exported package(s): %s" % (", ".join(exported) or "NONE"))
print("             packages=%(package)s packagedElement=%(packagedElement)s "
      "ownedAttribute=%(ownedAttribute)s ownedLiteral=%(ownedLiteral)s" % summary)
print("             EA extension: connectors=%(connector)s attributes=%(attribute)s "
      "diagrams=%(diagram)s documented=%(documented)s" % summary)
if not exported:
    sys.exit("no root-level package was exported")
if summary["connector"] == 0 or summary["documented"] == 0:
    sys.exit("the Enterprise Architect extension is empty (no connectors or no documentation)")
EOF

echo "scratch out:"
(cd "$STAGE/out" && find . -type d | sort | while read -r d; do echo "  $d: $(find "$d" -maxdepth 1 -type f | sed 's/.*\.//' | sort | uniq -c | tr '\n' ' ')"; done)

# One image set per diagram in each format: the EMF and PNG names must agree.
[ -d "$STAGE/out/Images" ] || fail "EA wrote no Images folder ($STAGE/out/Images)"
[ -d "$STAGE/out-png/Images" ] || fail "EA wrote no PNG Images folder ($STAGE/out-png/Images)"
emf_names=$(cd "$STAGE/out/Images" && ls | sed 's/\.emf$//' | sort)
png_names=$(cd "$STAGE/out-png/Images" && ls | sed 's/\.png$//' | sort)
[ -n "$emf_names" ] && [ "$emf_names" = "$png_names" ] \
    || fail "the EMF and PNG image sets do not cover the same diagrams"

# Install: the XMI verbatim, the image folder replaced wholesale.
mkdir -p "$OUT_DIR/Images"
rsync -a --delete "$STAGE/out/Images/" "$OUT_DIR/Images/"
rsync -a "$STAGE/out-png/Images/" "$OUT_DIR/Images/"
install -m 644 "$STAGE/out/$OUT_NAME" "$OUT_DIR/$OUT_NAME"
rm -f "$STAGE/model.qea"

echo "installed:   $OUT_DIR/$OUT_NAME ($(wc -c < "$OUT_DIR/$OUT_NAME" | tr -d ' ') bytes)"
echo "images:      $(ls "$OUT_DIR/Images" | sed 's/.*\.//' | sort | uniq -c | tr '\n' ' ') in $OUT_DIR/Images"
