from pathlib import Path
import os
import re

# file_picker is an Android library module. Its own compileSdk must be raised;
# changing only the consuming app module does not satisfy its AAR metadata check.
pub_cache = Path(os.environ.get("PUB_CACHE", str(Path.home() / ".pub-cache")))
packages = sorted(pub_cache.glob("hosted/pub.dev/file_picker-*/android"))
if not packages:
    raise SystemExit(f"Could not find file_picker Android module under {pub_cache}")

updated = []
for android_dir in packages:
    gradle_files = [p for p in (android_dir / "build.gradle", android_dir / "build.gradle.kts") if p.is_file()]
    if not gradle_files:
        raise SystemExit(f"Missing Gradle build file in {android_dir}")
    for gradle_file in gradle_files:
        source = gradle_file.read_text(encoding="utf-8")
        changed, count = re.subn(
            r"(?m)^(\s*compileSdk(?:Version)?\s*(?:=\s*)?)(?:flutter\.compileSdkVersion|\d+)(\s*(?://.*)?)$",
            r"\g<1>36\g<2>",
            source,
        )
        if count == 0:
            changed, count = re.subn(
            r"(?m)^(\s*compileSdk(?:Version)?\s*(?:=\s*)?)(?:flutter\.compileSdkVersion|\d+)(\s*(?://.*)?)$",
                r"\g<1>36\g<2>",
                source,
            )
        if count == 0:
            raise SystemExit(f"Could not find compileSdk declaration in {gradle_file}")
        if not re.search(r"(?m)^\s*compileSdk(?:Version)?\s*(?:=\s*)?36\s*$", changed):
            raise SystemExit(f"compileSdk 36 verification failed in {gradle_file}")
        gradle_file.write_text(changed, encoding="utf-8")
        updated.append(str(gradle_file))

if not updated:
    raise SystemExit("No file_picker Gradle file was updated")
print("Updated file_picker Android library compileSdk to 36:")
for path in updated:
    print(path)
