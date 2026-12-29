"""Download one Hugging Face file with its fast Xet transfer, continuing from the bytes already on disk.

"hf download" uses the same transfer, but starts a large file over after an interruption.
"""
from pathlib import Path
import sys
import time

from hf_xet import XetFileInfo, XetSession
from huggingface_hub import get_hf_file_metadata, hf_hub_url
from huggingface_hub.utils._xet import refresh_xet_connection_info


def fetch(url, part, size):
    source = get_hf_file_metadata(url, token=False).xet_file_data
    access = refresh_xet_connection_info(file_data=source, headers={})
    start = part.stat().st_size if part.exists() else 0
    group = XetSession().new_download_stream_group(
        endpoint=access.endpoint, token=access.access_token, token_expiry_unix_secs=access.expiration_unix_epoch,
        token_refresh_url=source.refresh_route, token_refresh_headers={})
    done, began, shown = start, time.monotonic(), 0
    with part.open("ab") as out:
        for data in group.download_stream(XetFileInfo(source.file_hash, size), start=start):
            out.write(data)
            done += len(data)
            now = time.monotonic()
            if now - shown > 1:
                shown = now
                speed = (done - start) / max(now - began, 0.1)
                left = (size - done) / max(speed, 1) / 60
                print(f"\r  {done / 2**30:6.1f} of {size / 2**30:.1f} GB  {speed / 2**20:5.0f} MB/s  {left:4.0f} min left ", end="", flush=True)
    print()


def main():
    repo, revision, name, size, part = sys.argv[1:]
    size, part = int(size), Path(part)
    url = hf_hub_url(repo, name, revision=revision)
    for attempt in range(5):
        if part.exists() and part.stat().st_size >= size:
            return
        if part.exists() and part.stat().st_size:
            print(f"  Continuing at {part.stat().st_size / 2**30:.1f} GB.", flush=True)
        try:
            fetch(url, part, size)
        except Exception as error:
            print(f"\n  The connection dropped: {error}", flush=True)
            time.sleep(5 * (attempt + 1))
    if not part.exists() or part.stat().st_size < size:
        sys.exit(1)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        sys.exit(1)
