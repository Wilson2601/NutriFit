"""Chat photos: any picture becomes a JPEG of at most 1024 px on the long side, so a message stays small."""
import base64
import io

from PIL import Image, ImageOps, UnidentifiedImageError

from app.photo_check import PhotoError, decode_base64

MAX_SIDE = 1024
MIN_SIDE = 32


def process_chat_image(image_base64: str) -> str:
    raw = decode_base64(image_base64)
    try:
        img = Image.open(io.BytesIO(raw))
        img.load()
    except (UnidentifiedImageError, OSError, ValueError):
        raise PhotoError("That file is not a picture we can use. Please choose a JPG or PNG photo.")
    img = ImageOps.exif_transpose(img).convert("RGB")
    if min(img.size) < MIN_SIDE:
        raise PhotoError("That picture is too small.")
    img.thumbnail((MAX_SIDE, MAX_SIDE), Image.LANCZOS)
    out = io.BytesIO()
    img.save(out, "JPEG", quality=75, optimize=True)
    return base64.b64encode(out.getvalue()).decode()
