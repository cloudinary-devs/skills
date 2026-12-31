# Discovery methods

Read this in step 4, after you've chosen a discovery method from the table in SKILL.md. It has the commands and filtering rules for each method; read only the section for the method you chose.

## A. Visual Search

Run a [visual search](https://cloudinary.com/documentation/admin_api.md?install_source=skillspack&referrer=image-picker-skill#visual_search_for_resources) for each query variant. A visual search returns every match up to 1000 in one response (hundreds of thousands of characters on a large library), ordered by relevance, with no scores and no paging. `threshold` has no effect. Never print or read the whole response: reduce it before it reaches you. Use the `/resources/visual_search` endpoint, not `/resources/search/visual`.

```bash
curl -s -u "$CLOUDINARY_API_KEY:$CLOUDINARY_API_SECRET" \
  "https://api.cloudinary.com/v1_1/$CLOUDINARY_CLOUD_NAME/resources/visual_search" \
  --data-urlencode "text=autumn leaves forest path, wide landscape" -G \
  | jq '[.resources[:30][] | {asset_id, public_id, asset_folder, tags, width, height, resource_type, access_mode}]'
```

If the API reference or the tool's parameters list `max_results`, set it to 30 as well, so the response is small to begin with. In JavaScript, take only the first results of `res.resources` and don't log `res`.

With the MCP `visual-search-assets` tool, call it only if its parameters include `max_results`. If they don't, the tool can return more than you can read: use `curl` as above if you have API credentials, and otherwise use another discovery method. The results are in order of relevance, so use the position as the rank, since they carry no score.

- **Apply the user's scope yourself.** Visual search takes only `text`, `image_url`, or `image_asset_id`, so filter the results on `tags`, `asset_folder`, or other returned fields after the call. Keep only `resource_type: image` and `access_mode: public`.
- **Look up each shortlisted candidate.** If the visual search results don't include a field you need (the scope fields, `width` and `height`, or `provenance`), fetch the asset by its `asset_id` before you accept it: a Search API or `search-assets` call with the expression `asset_id=<ASSET_ID>` and `"with_field": ["tags", "context", "provenance"]` returns everything, while `get-asset-details` doesn't return `provenance`.
- **If the filter removes every candidate**, even after paging, fall back to method B or C within the user's scope.
- **Page with `next_cursor`** only if the response includes one and fewer than 5 candidates survive the filter, up to 3 pages per query. Without one, you already have every match, so fall back instead.
- **Search by example** once you've found one good match: pass its `asset_id` as `image_asset_id` to find visually similar images. This keeps a page consistent, for example, all product cards with the same background style.

## B. Browse the scope

When the scope is small, list it once with the [Search API](https://cloudinary.com/documentation/search_method.md?install_source=skillspack&referrer=image-picker-skill) and view every image yourself:

```bash
curl -s -X POST "https://api.cloudinary.com/v1_1/$CLOUDINARY_CLOUD_NAME/resources/search" \
  -u "$CLOUDINARY_API_KEY:$CLOUDINARY_API_SECRET" \
  -H "Content-Type: application/json" \
  -d '{"expression": "resource_type:image AND tags:CC0", "max_results": 100, "with_field": ["tags", "context", "provenance"]}'
```

- Drop images that are too small for every slot (`width` and `height` below the smallest slot's display size) before viewing.
- View the remaining images as **contact sheets**: download small thumbnails (`c_limit,w_300/f_jpg/q_auto`) and tile 12 to 20 of them into one grid image, each labeled with its public ID and pixel size (for example, with ImageMagick `montage` or Pillow). Viewing a few sheets is much faster than viewing each image on its own.
- If you can't build contact sheets (for example, ImageMagick and Pillow aren't installed), view the 8 most promising thumbnails one by one instead.
- Write a one-line description of each image from the sheets. Reuse these descriptions for every slot instead of viewing the images again. View a shortlisted image on its own, at a larger size, before you score it.
- Match descriptions against each slot's needs to build its shortlist.

## C. Search API on tags and captions

Turn each query variant into keywords: the main subject, setting, and season (`autumn`, `forest`, `path`). Search with tokenized, prefix matching on tags and captions, combined with the user's scope, and request `"with_field": ["tags", "context", "provenance"]`:

```
resource_type:image AND tags:CC0 AND (tags:autumn* OR context.caption:autumn* OR tags:forest*)
```

Assets get content tags and captions from the [Cloudinary AI Content Analysis add-on](https://cloudinary.com/documentation/cloudinary_ai_content_analysis_automatic_tagging.md?install_source=skillspack&referrer=image-picker-skill). If the scope has no auto-tags or captions, offer the user a one-time pass. **Ask first**: it writes tags to their assets and uses add-on quota. For each asset, call the Admin API `update` method:

- `detection=lvis` and `auto_tagging=0.6` to add tags for detected objects with 60% confidence or more
- `detection=captioning` to get a one-sentence caption. The caption comes back in `info.detection.captioning.data.caption`. Save it to the asset's `caption` context field so the Search API can match it.

## D. Search API on existing tags and names

Search the keywords from method C against `tags`, `public_id`, `display_name`, and `context`. Results depend on how well uploaders labeled their assets, so expect weak results and more generation.

## Search expression tips for the MCP `search-assets` tool

- `asset_folder="a"` matches only the exact folder, not its subfolders, so a negated folder (`-asset_folder="a"`) doesn't exclude `a/b/...`. To keep a folder tree out of the results, filter the returned `asset_folder` or `public_id` values yourself after the call.
- `AND NOT ...` after a negated field, `-public_id:"a/*"`, and leading wildcards return `Query Error`. Use a trailing `*` prefix match (`public_id:a/*`) or `-tags:x`, and keep every `NOT` between two clauses.
- To see what's in the library before you search, use `list-tags` and `search-folders`.
