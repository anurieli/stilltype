#!/usr/bin/env python3
"""Make a relocatable, self-contained arm64 .app with the default weights."""
import argparse, hashlib, os, pathlib, plistlib, shutil, subprocess, tempfile
import signing
p = argparse.ArgumentParser()
p.add_argument("--cache",type=pathlib.Path,required=True)
p.add_argument("--output",type=pathlib.Path,required=True)
p.add_argument("--identity",help="Code-signing identity. Default: a stable local one, created on first use. Use - for ad-hoc.")
a = p.parse_args()
base = pathlib.Path(__file__).resolve().parents[1]
cache, dest = a.cache.resolve(), a.output.resolve()
if dest.name!="OpenSpeech.app": p.error("Output filename must be OpenSpeech.app")
cache.mkdir(parents=True,exist_ok=True)
dest.parent.mkdir(parents=True,exist_ok=True)
sign = ["codesign","--force",*(["--sign",a.identity] if a.identity else signing.local_identity())]
def run(*args):
    subprocess.run([str(v) for v in args],check=True,cwd=base)
model = (base/"Resources/DefaultModel.txt").read_text().strip()
model_id = "Utter" if model.startswith("utter-") else model.split("-")[1]
models = cache/"models"
run("python3",base/"Scripts/assets.py",models,"speech",model_id)
tag = "b13642"
runtime = cache/"runtime"
runtime.mkdir(exist_ok=True)
archive = runtime/"llama.tgz"
sha = "cd5db71ee7df422755713c3d94a3efd8d4bc4c4f58b8ec16f9dc8df11273ebcc"
if not archive.exists() or hashlib.sha256(archive.read_bytes()).hexdigest()!=sha:
    run("/usr/bin/curl","-q","-fLsS","--retry","3",f"https://github.com/ggml-org/llama.cpp/releases/download/{tag}/llama-{tag}-bin-macos-arm64.tar.gz","-o",archive)
if hashlib.sha256(archive.read_bytes()).hexdigest()!=sha: raise RuntimeError("Runtime checksum mismatch")
run("tar","-xzf",archive,"-C",runtime)
engine = runtime/("llama-"+tag)
scratch = cache/"build"
run("swift","build","-c","release","--scratch-path",scratch)
bin_dir = pathlib.Path(subprocess.check_output(["swift","build","-c","release","--scratch-path",str(scratch),"--show-bin-path"],cwd=base,text=True).strip())
with tempfile.TemporaryDirectory(dir=dest.parent,prefix=".openspeech-build-") as staging:
    app = pathlib.Path(staging)/"OpenSpeech.app"
    contents = app/"Contents"
    macos, resources, helper = contents/"MacOS",contents/"Resources",contents/"Helpers/Inference"
    for path in [macos,resources,helper,resources/"Models"]: path.mkdir(parents=True,exist_ok=True)
    shutil.copy2(bin_dir/"OpenSpeech",macos/"OpenSpeech")
    shutil.copytree(models/"Speech",resources/"Models/Speech")
    shutil.copy2(models/model,resources/"Models"/model)
    for name in ["Models.json","DefaultModel.txt"]: shutil.copy2(base/"Resources"/name,resources/name)
    shutil.copytree(base/"Licenses",resources/"Licenses")
    shutil.copy2(base/"LICENSE",resources/"Licenses/OpenSpeech-MIT.txt")
    shutil.copy2(engine/"LICENSE",resources/"Licenses/llama.cpp.txt")
    # Install only libraries reachable from the inference executable. Preserve the
    # exact sonames referenced by Mach-O load commands; flatten release symlinks.
    queue,seen = ["llama-server"],set()
    while queue:
        name=queue.pop()
        if name in seen: continue
        seen.add(name)
        shutil.copy2(engine/name,helper/name)
        linked=subprocess.check_output(["otool","-L",str(engine/name)],text=True)
        for line in linked.splitlines()[1:]:
            dep=line.strip().split(" (")[0]
            if dep.startswith("@rpath/"): queue.append(dep.split("/")[-1])
    run("clang","-O2","-arch","arm64","-mmacosx-version-min=15.0",base/"Scripts/worker.c","-o",helper/"openspeech-worker")
    for binary in helper.iterdir(): run(*sign,binary)
    iconset=pathlib.Path(staging)/"Icon.iconset"
    run("swift",base/"Scripts/icon.swift",iconset)
    run("iconutil","-c","icns",iconset,"-o",resources/"OpenSpeech.icns")
    with (contents/"Info.plist").open("wb") as f:
        plistlib.dump(dict(CFBundleName="OpenSpeech",CFBundleDisplayName="OpenSpeech",CFBundleExecutable="OpenSpeech",
            CFBundleIdentifier="local.stilltype.studio",CFBundleShortVersionString="1.7.1",CFBundleVersion="19",
            CFBundlePackageType="APPL",CFBundleIconFile="OpenSpeech",LSMinimumSystemVersion="15.0",LSUIElement=True,
            NSHighResolutionCapable=True,NSMicrophoneUsageDescription="Record your dictation locally while the recording indicator is visible.",
            NSInputMonitoringUsageDescription="Recognize your dictation shortcuts when you are typing in another app."),f)
    run(*sign,app)
    run("codesign","--verify","--strict","--deep",app)
    backup=pathlib.Path(staging)/"previous.app"
    if dest.exists(): dest.rename(backup)
    try: app.rename(dest)
    except BaseException:
        if backup.exists(): backup.rename(dest)
        raise
print(dest)

