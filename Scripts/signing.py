"""A stable self-signed identity for local builds.

macOS ties Accessibility approval to the code signature. An ad-hoc signature is
the hash of one build, so every update silently loses the approval. Signing each
build with the same certificate keeps it.

The key lives in its own keychain outside the repository. The certificate is not
trusted system-wide and does not replace Developer ID or notarization. Anyone who
has the key can sign code that inherits this app's approvals, so never share it.
"""
import os, pathlib, secrets, subprocess, tempfile

FOLDER = pathlib.Path.home()/".config/openspeech-signing"
CONFIG = """[req]
distinguished_name=name
x509_extensions=usage
prompt=no
[name]
CN=OpenSpeech Local Signing
[usage]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
"""

def _run(*args):
    done = subprocess.run([str(v) for v in args],capture_output=True,text=True)
    # Never echo the arguments: some hold the keychain password.
    if done.returncode: raise RuntimeError(f"{args[0]} {args[1]} failed: {done.stderr.strip()}")
    return done.stdout

def _create(folder):
    folder.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(dir=folder.parent,prefix=".openspeech-signing-") as temporary:
        staging = pathlib.Path(temporary)/"new"
        staging.mkdir(mode=0o700)
        work = pathlib.Path(temporary)
        password = secrets.token_hex(24)
        (work/"config").write_text(CONFIG)
        openssl = "/usr/bin/openssl"
        _run(openssl,"req","-x509","-newkey","rsa:2048","-nodes","-days","7300","-config",work/"config","-keyout",work/"key.pem","-out",work/"certificate.pem")
        _run(openssl,"pkcs12","-export","-inkey",work/"key.pem","-in",work/"certificate.pem","-out",work/"identity.p12","-passout","pass:"+password)
        chain = staging/"signing.keychain-db"
        _run("security","create-keychain","-p",password,chain)
        _run("security","import",work/"identity.p12","-k",chain,"-P",password,"-T","/usr/bin/codesign")
        _run("security","set-key-partition-list","-S","apple-tool:,apple:,codesign:","-s","-k",password,chain)
        digest = _run(openssl,"x509","-in",work/"certificate.pem","-noout","-fingerprint","-sha1").split("=")[1].strip().replace(":","")
        (staging/"identity").write_text(digest)
        secret = os.open(staging/"password",os.O_CREAT|os.O_WRONLY|os.O_EXCL,0o600)
        with os.fdopen(secret,"w") as f: f.write(password)
        staging.rename(folder)

def local_identity(folder=FOLDER):
    """codesign arguments for the local identity, creating it on first use."""
    if not folder.exists(): _create(folder)
    chain = folder/"signing.keychain-db"
    _run("security","unlock-keychain","-p",(folder/"password").read_text(),chain)
    return ["--keychain",str(chain),"--sign",(folder/"identity").read_text()]
