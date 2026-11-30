#!/usr/bin/env bash
# Assert the factual claims the cloudinary-asset-migration skill makes.
#
# Every check maps to a specific line of guidance. A failure means the skill is
# stale (the docs changed under it), not that any code is broken.
#
#   ./tests/cloudinary-asset-migration/skill-claims.sh
#
# Needs network access to the public Cloudinary docs. No credentials, and
# nothing is uploaded.

set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
SKILL="$HERE/../../skills/use-cases/cloudinary-asset-migration"
DOCS="https://cloudinary.com/documentation"

# shellcheck source=lib.sh
. "$HERE/lib.sh"

# Checks a vendor page for an exact string (curl into a variable, not a pipe, so
# pipefail can't turn an early grep exit into a false failure).
page_has() {
  local label=$1 url=$2 needle=$3 body
  body=$(curl -s -L --max-time 60 "$url")
  if grep -qF -- "$needle" <<<"$body"; then _ok "$label"; else _no "$label" "missing '$needle': $url"; fi
}

# doc_has <label> <page> <substring>   : assert a docs page (.md) contains text.
# Reads the whole page before matching: piping curl into `grep -q` fails under
# pipefail on large pages, because grep exits early and curl gets SIGPIPE.
doc_has() {
  local label=$1 page=$2 needle=$3 body
  body=$(curl -s -L --max-time 60 "$DOCS/$page.md")
  if grep -qF -- "$needle" <<<"$body"; then
    _ok "$label"
  else
    _no "$label" "missing '$needle': $DOCS/$page.md"
  fi
}

section "Methods (SKILL.md, Choose the migration method)"
doc_has "cld migrate takes an upload mapping and a URL file" \
  cloudinary_cli "migrate [[command options](#migrate_command_options)] [upload_mapping]"
doc_has "cld sync has a keep-unique flag (a push deletes otherwise)" \
  cloudinary_cli "-K, --keep-unique"
doc_has "cld clone doesn't copy structured metadata" \
  cloudinary_cli "doesn't support cloning structured metadata"
doc_has "cld clone copies tags and context only with -fi" \
  cloudinary_cli "Specify whether to copy tags and context"

section "Planning (SKILL.md, Plan the migration)"
doc_has "public ID is unique per resource_type and delivery type" \
  cloudinary_glossary "only required unique within a specific \`resource_type\` and \`type\`"
doc_has "upload response flags an existing asset" \
  upload_images '"existing": true'
doc_has "metadata CSV import is capped at 10,000 assets" \
  dam_admin_structured_metadata "up to 10,000 assets in a single import"
doc_has "cloud name can change only under 1000 assets" \
  migration "less than 1000 assets"
doc_has "private storage can be an upload source" \
  upload_parameters "Upload from a private storage URL"
doc_has "an allowlisted bucket is passed as an s3:// URL" \
  upload_parameters "s3://my-bucket/"
doc_has "uploads without a mandatory field value fail" \
  dam_admin_structured_metadata "their upload calls will fail"
doc_has "display names can't include forward slashes" \
  image_upload_api_reference_upload "can't include forward slashes (/)"
doc_has "upload response says overwritten or existing" \
  image_upload_api_reference_upload "whether the asset was \`overwritten\` or \`existing\`"
doc_has "Admin API usage reports media limits" \
  admin_api_usage '"media_limits"'

section "Images (SKILL.md, Get the originals)"
doc_has "camera RAW support is ARW, CR2, and CR3" \
  image_format_support ".arw, .cr2, .cr3"

section "Source-platform claims (references/source-platforms.md)"
file_has "YouTube recorded as having no API path" \
  "$SKILL/references/source-platforms.md" "No API path"
file_has "Brightcove /sources trap is called out" \
  "$SKILL/references/source-platforms.md" "returns \*\*transcoded renditions\*\*"
page_has "Vimeo documents a source-quality file" \
  "https://developer.vimeo.com/api/reference/response/video-file" "\`source\` - The video's source file."
file_has "Vimeo source depends on the keep-source setting" \
  "$SKILL/references/source-platforms.md" "Keep source video files"

summary
