# Preparing product media

Read this when the product's media is not on Cloudinary yet, or is untagged.
For general upload concerns (presets, signed uploads, large files) use
cloudinary-upload; this file covers only the conventions the gallery needs.

Uploading creates assets on the user's account. Show the plan (file count,
public IDs, tags) and wait for approval before running it. If a public ID
already exists, an upload replaces it by default: check before running.
Credentials come from the user's own configuration (the `CLOUDINARY_URL`
environment variable, or the cloud name, API key and API secret set separately).
Never ask the user to paste them in chat or put them in files. Never print the
API secret or the `CLOUDINARY_URL` value, and never type the secret into a
command. Before uploading, confirm they are set without displaying their
values. If they aren't, offer to guide the user through configuring them in
their own project, and wait for them to say it's done. If the user needs to
verify they work, make a simple SDK or API call instead.

## Naming and tagging convention

| Media | Public ID | Tag |
| --- | --- | --- |
| Images | `products/<sku>/<sku>_<nn>` (`_01`, `_02`, …) | `<sku>` |
| Video | `products/<sku>/<sku>_video_<nn>` | `<sku>` (fetched with `mediaType: "video"`) |
| 360 frames | `products/<sku>/<sku>_360_<nn>`, zero-padded | `<sku>-360` |
| 3D model | `products/<sku>/<sku>_model` | `<sku>-3d` if you have several, else use the public ID |

Why this shape:

- The gallery orders the assets it finds by tag alphanumerically by public ID,
  so the zero-padded suffix sets the display order, including the order of spin
  frames. Assets you list individually by public ID keep the order you list
  them in.
- A product's images and videos can share a tag because `mediaType` selects
  which of them to fetch. Spin frames are images, so they need their own tag or
  they would also appear as ordinary images.
- Tag-based lists return up to 1000 assets and are not paginated. One tag per
  product keeps lists small.
- The widget shows only assets of delivery type `upload`.

## Linking assets to products

| Method | Use when | Notes |
| --- | --- | --- |
| Tag per product (the default here) | An asset may belong to more than one product, such as a shared lifestyle shot | The widget fetches by tag, so no code change when media is added |
| SKU in the public ID | Each asset belongs to exactly one product | Easy to read, but renaming an asset changes its URL |
| A structured metadata field for the SKU | You need to find a product's assets from your own code, or filter in the Media Library | Create a string field (its `external_id`, for example `sku`), set it on upload or update, then look assets up with the Search API expression `metadata.sku=sku-1042`. A new value is searchable a few seconds later. See the [e-commerce guide](https://cloudinary.com/documentation/ecommerce_workflows_product.md?install_source=skillspack&referrer=storefront-skill) |

Tags and a metadata field can be used together. Do not rely on filenames alone
when the same file may serve several products.

## Keep product images consistent

If the catalog's photos differ in background, margins or size, apply one named
transformation to all of them instead of repeating the steps in every URL. It
keeps URLs short and means one place to change. Creating one changes the
account, so show the definition and wait for approval:

```bash
# CLOUDINARY_URL is cloudinary://<key>:<secret>@<cloud>; the secret is never echoed
CLOUD=${CLOUDINARY_URL##*@}; AUTH=${CLOUDINARY_URL#cloudinary://}; AUTH=${AUTH%@*}
curl -s -u "$AUTH" -X POST "https://api.cloudinary.com/v1_1/$CLOUD/transformations" \
  --data-urlencode "name=pdp_product_images" \
  --data-urlencode "transformation=<steps to apply to every product image>"
```

Use it in the widget by listing it inside `transformation`:

```js
{ tag: "sku-1042", transformation: { transformation: ["pdp_product_images"] } }
```

Widget 2.0.3 adds it after the widget's own default crop (`.../t_pdp_product_images/...`).
Add `prefixed: false` to run it before the defaults, for example when it
removes a background. A `named: [...]` key is silently ignored, so use
`transformation`. In a PLP card URL write `t_pdp_product_images` directly.
Changing a named transformation later affects only newly generated derived
images. For normalisation at upload time, put the steps in an upload preset
(cloudinary-upload).

## Clean or consistent backgrounds

This is an offer, not a default. Removing a background changes how the product
looks, and some users want their photos as shot (lifestyle shots, models,
products shown in context). Never add it to a URL, a named transformation or an
upload preset unasked. If the photos have cluttered or mixed backdrops, say so
once, briefly, and wait for a yes. If they decline, leave the images as they are
and do not raise it again. Once they agree, remove the background with
`e_background_removal` (see the [background removal guide](https://cloudinary.com/documentation/background_removal.md?install_source=skillspack&referrer=storefront-skill)), then pad onto
one colour so every product sits on the same backdrop:

```
e_background_removal/c_pad,ar_3:4,b_rgb:F4F1EC
```

Show them the steps before you create anything. Put them in the named
transformation from the section above, with
`prefixed: false` in the widget so they run before the widget's own crop. It is
a delivery transformation: it leaves the original untouched and uses
transformation credits. Three things to know:

- The first request for each URL can return **423** while the image is
  generated, and a retry a few seconds later succeeds. Request each card and
  gallery URL once before launch so shoppers never get the 423.
- Check the result against the real product. Reflective, transparent and
  white-on-white products can lose edges or parts.
- Without a pad step the result has a transparent background. Keep a format
  that supports transparency, which `f_auto` normally does, and do not force
  `f_jpg`.

To place the product in a generated scene instead, `e_gen_background_replace`
is also available. Read the
[generative background replace guide](https://cloudinary.com/documentation/generative_background_replace.md?install_source=skillspack&referrer=storefront-skill) before using it, and offer it only
when the user asks for scenes.

## Upload with the Node SDK

```js
// upload-product.mjs   run: node upload-product.mjs sku-1042 ./media/sku-1042
import { v2 as cloudinary } from "cloudinary"; // reads CLOUDINARY_URL
import { readdir } from "node:fs/promises";
import path from "node:path";

const [sku, dir] = process.argv.slice(2);
if (!sku || !dir) {
  console.error("usage: node upload-product.mjs <sku> <directory>");
  process.exit(1);
}

const files = (await readdir(dir)).sort();
for (const [i, file] of files.entries()) {
  const n = String(i + 1).padStart(2, "0");
  const ext = path.extname(file).toLowerCase();
  const isVideo = [".mp4", ".mov", ".webm"].includes(ext);
  const result = await cloudinary.uploader.upload(path.join(dir, file), {
    public_id: `products/${sku}/${sku}_${isVideo ? "video_" : ""}${n}`,
    resource_type: isVideo ? "video" : "image",
    tags: [sku],
    context: { alt: path.parse(file).name.replaceAll("-", " ") }, // placeholder: write real alt text
  });
  console.log(result.public_id);
}
```

Install the SDK with `npm install cloudinary`. The `context.alt` value feeds the
gallery's alt text (`accessibilityProps`, see pdp-widget.md): replace the
filename-derived placeholder with real descriptions before shipping. For
images named by a catalog, take the names from the catalog instead of the loop
index.

## 360 spin frames

Capture one image per equal rotation step of the product. The number of frames
is a quality choice; the widget accepts whatever the tag holds. Upload them as
images with the same tag and zero-padded public IDs:

```js
for (let i = 1; i <= 36; i++) {
  const n = String(i).padStart(2, "0");
  await cloudinary.uploader.upload(`./spin/frame-${n}.jpg`, {
    public_id: `products/sku-1042/sku-1042_360_${n}`,
    tags: ["sku-1042-360"],
  });
}
```

Check the order before shipping:

```bash
curl -s "https://res.cloudinary.com/your-cloud-name/image/list/sku-1042-360.json" \
  | python3 -c "import sys,json; print(*sorted(r['public_id'] for r in json.load(sys.stdin)['resources']), sep='\n')"
```

Expected: the frames in the order they should rotate. If frame 10 sits between 1
and 2, the names are not padded. Frames should all have the same dimensions and
the product centred, or the spin wobbles. A spin set made from a panoramic
image is covered in this
[blog post](https://cloudinary.com/blog/how-to-turn-360-panoramic-images-into-360-spin-sets).

## 3D models

The widget supports **GLB** only. Other formats are converted on upload, and
the conversion can fail, so convert to GLB before uploading. For a model made
of several files (textures), ZIP the folder. Upload as an **image** resource
type, not raw, or the widget cannot use it:

```js
await cloudinary.uploader.upload("./models/sku-1042.glb", {
  public_id: "products/sku-1042/sku-1042_model",
  resource_type: "image",
});
```

Then reference it with `{ publicId: "products/sku-1042/sku-1042_model", mediaType: "3d" }`.
Model delivery and conversion options are in the
[3D transformations guide](https://cloudinary.com/documentation/transformations_on_3d_models.md?install_source=skillspack&referrer=storefront-skill).

## Existing assets with no tags

Tag them in place rather than re-uploading (a re-upload replaces assets and
uses quota). With the Upload API, `cloudinary.uploader.add_tag("sku-1042", [publicIds])`
adds a tag to assets by public ID.

Ask the user how to link each asset to its product: they can tag the assets
themselves, or you can read the product from the public IDs when they already
contain it (for example `blue-shirt_front` or `sku-1042_02`). For the second
route, work out the naming pattern, then show a table of public ID and proposed
tag. Mark any asset whose name does not fit the pattern, or could belong to more
than one product, as unmatched instead of guessing. Show the whole table and
wait for approval before tagging, since this changes the account.

## Validate

| Check | Expected | On failure |
| --- | --- | --- |
| `curl -s -o /dev/null -w '%{http_code}' https://res.cloudinary.com/your-cloud-name/image/list/<tag>.json` | `200` | `404`: no asset with that tag and type. `401` with the response header `x-cld-error: Resources of type list are restricted in this account`: the Resource list restriction is on (see SKILL.md prerequisites) |
| Same URL with `/video/list/` | `200` for tags that have videos | Tag set on an image, not the video |
| The returned `public_id`s | In display order | Rename with zero padding |
