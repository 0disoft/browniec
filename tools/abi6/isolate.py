"""Linux-only, explicit isolated review. No fallback to the host process."""
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import tempfile

SDK=Path(__file__).resolve().parents[1]
MAX_DOCUMENT=2**21
MAX_REPORT=2**20

def snapshot(path,dest):
    # Only the host chooses paths. Never wait on a pipe or read device data.
    with os.fdopen(os.open(path,os.O_RDONLY|os.O_NONBLOCK|os.O_NOFOLLOW),"rb") as f:
        if not stat.S_ISREG(os.fstat(f.fileno()).st_mode):
            raise ValueError("review inputs must be regular files")
        data=f.read(MAX_DOCUMENT+1)
    if len(data)>MAX_DOCUMENT:
        raise ValueError("review input exceeds 2 MiB")
    dest.write_bytes(data)

def command(folder):
    return ["/usr/bin/bwrap","--unshare-all","--die-with-parent","--new-session",
            "--clearenv","--cap-drop","ALL","--ro-bind","/usr","/usr",
            "--symlink","usr/lib","/lib","--symlink","usr/lib64","/lib64",
            "--ro-bind",SDK/"bin","/sdk/bin","--ro-bind",SDK/"lib","/sdk/lib",
            "--ro-bind",folder,"/input","--remount-ro","/","--",
            "/usr/bin/prlimit","--as=536870912","--cpu=12","--core=0",
            f"--fsize={MAX_REPORT}","--nofile=32","--","/usr/bin/python3","-I","-B","-S"]

def review(args):
    checking=args.cmd=="policy-check"
    if not checking and not re.fullmatch("[0-9a-f]{64}",args.approved_sha256):
        raise ValueError("expected a lowercase SHA-256 suite digest")
    with tempfile.TemporaryDirectory() as tmp,tempfile.TemporaryFile() as output:
        names=("source",) if checking else ("baseline","candidate","suite")
        for name in names:
            snapshot(getattr(args,name),Path(tmp)/name)
        child=command(tmp)+["-c","import runpy,sys; sys.path.insert(0,'/sdk/bin'); "
                            "runpy.run_path('/sdk/bin/brownie',run_name='__main__')",
                            args.cmd]
        if checking:
            child.append("/input/source")
        else:
            child.extend(["/input/baseline","/input/candidate","--suite","/input/suite",
                          "--approved-sha256",args.approved_sha256])
        try:
            process=subprocess.run(child,stdin=subprocess.DEVNULL,stdout=output,
                                   stderr=subprocess.DEVNULL,env={},timeout=30)
            if process.returncode==2:
                raise RuntimeError("isolated policy input rejected; check the manifest, suite and approvals")
            output.seek(0)
            result=json.loads(output.read(MAX_REPORT))
            if checking:
                if process.returncode or not re.fullmatch("[0-9a-f]{64}",result["digest"]):
                    raise ValueError
            elif (result.get("schema")!="brownie.policy-review/1" or
                result.get("status") not in ("different","equivalent","unreproducible") or
                process.returncode!=int(result["status"]=="unreproducible")):
                raise ValueError
        except RuntimeError as exc:
            raise ValueError(str(exc)) from exc
        except (OSError,ValueError,KeyError,TypeError,AttributeError,subprocess.TimeoutExpired,RecursionError) as exc:
            raise ValueError("isolated review unavailable or interrupted; check bubblewrap, namespaces and resource limits") from exc
        print(json.dumps(result))
        return process.returncode
