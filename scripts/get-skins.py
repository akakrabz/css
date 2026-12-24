#!/usr/bin/env python3
"""Adds weapon and knife skins from GameBanana to the server.

  ./get-skins.py starter                  add the butterfly knives in STARTER below
  ./get-skins.py add 212871               add a CS:S skin by the number in its GameBanana link
  ./get-skins.py add 212871 "My Karambit" the same, with your own menu name
  ./get-skins.py list                     show the skins you have
  ./get-skins.py remove SKIN_ID           remove one (IDs are shown by "list")

Restart the server afterwards. Players pick skins in game with !skins.

A normal CS:S skin replaces the game's own files, so a server can't send it to
players. This tool copies each skin to its own folder and updates the paths
inside the model and its materials so it can.
"""
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SKINS = ROOT / "skins"
LIST = ROOT / "config" / "weapon-skins.txt"
SERVER = ROOT / "server" / "cstrike"
CACHE = Path(os.environ.get("SKIN_CACHE") or SKINS / "downloads")
API = "https://gamebanana.com/apiv11/Mod/{}/ProfilePage"
DOWNLOAD = "https://gamebanana.com/dl/{}"

# Butterfly Knives Pack v1.1 by modderfreak. Its author allows changing and
# sharing it. Each finish is a small archive inside the main one.
FINISHES = "materials/models/weapons/v_models/butterfly/"
STARTER = {
    "file": 260908,
    "name": "butterfly_knives_pack_v11_mf.rar",
    "md5": "018565aedd3c8ffbaf761b7246575f08",
    "skins": [
        ("butterfly", "Butterfly", None),
        ("butterfly_blackgold", "Butterfly Black Gold (Sylon)", FINISHES + "Sylon_BlackGold.rar"),
        ("butterfly_redgold", "Butterfly Red Gold (Sylon)", FINISHES + "Sylon_RedGold.rar"),
        ("butterfly_red", "Butterfly Red (Racer445)", FINISHES + "Racer445_Red.rar"),
        ("butterfly_twotone", "Butterfly Two-Tone", FINISHES + "modderfreak_2tone.rar"),
    ],
}

WEAPONS = {
    "knife_t": "knife", "pist_usp": "usp", "pist_glock18": "glock", "pist_deagle": "deagle",
    "pist_p228": "p228", "pist_fiveseven": "fiveseven", "pist_elite": "elite",
    "rif_ak47": "ak47", "rif_m4a1": "m4a1", "rif_aug": "aug", "rif_sg552": "sg552",
    "rif_galil": "galil", "rif_famas": "famas", "snip_awp": "awp", "snip_scout": "scout",
    "snip_g3sg1": "g3sg1", "snip_sg550": "sg550", "smg_mp5": "mp5navy", "smg_p90": "p90",
    "smg_tmp": "tmp", "smg_mac10": "mac10", "smg_ump45": "ump45", "shot_m3super90": "m3",
    "shot_xm1014": "xm1014", "mach_m249para": "m249",
}
MODEL_PARTS = (".vvd", ".dx80.vtx", ".dx90.vtx", ".sw.vtx", ".phy")


class SkinError(Exception):
    """A problem with one skin that should be shown without a traceback."""


# --- Downloading and unpacking ---

def fetch(url, dest=None):
    request = urllib.request.Request(url, headers={"User-Agent": "tungHop-skins/1.0"})
    try:
        with urllib.request.urlopen(request, timeout=60) as reply:
            if dest is None:
                return reply.read()
            with open(dest, "wb") as out:
                shutil.copyfileobj(reply, out)
    except OSError as error:
        raise SkinError(f"couldn't download {url}: {error}") from error
    return None


def get_archive(file_id, name, md5):
    """Returns the archive's path, downloading it if it isn't cached."""
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / f"{file_id}-{re.sub(r'[^A-Za-z0-9._-]', '_', name)}"
    if not path.exists() or file_md5(path) != md5:
        print(f"  Downloading {name}...")
        part = path.with_name(path.name + ".part")
        fetch(DOWNLOAD.format(file_id), part)
        if file_md5(part) != md5:
            part.unlink()
            raise SkinError("the download doesn't match GameBanana's checksum")
        part.replace(path)
    return path


def file_md5(path):
    digest = hashlib.md5()
    with open(path, "rb") as file:
        for block in iter(lambda: file.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def unpack(archive, folder):
    archive, folder = Path(archive), Path(folder)
    folder.mkdir(parents=True, exist_ok=True)
    if zipfile.is_zipfile(archive):
        with zipfile.ZipFile(archive) as file:
            file.extractall(folder)
        return
    tools = [
        ["unrar", "x", "-idq", "-y", "-p-", str(archive), str(folder) + "/"],
        ["7z", "x", "-y", "-bd", "-p", f"-o{folder}", str(archive)],
        ["7zz", "x", "-y", "-bd", "-p", f"-o{folder}", str(archive)],
        ["unar", "-q", "-f", "-D", "-o", str(folder), str(archive)],
        ["bsdtar", "-xf", str(archive), "-C", str(folder)],
    ]
    tried = False
    for command in tools:
        if shutil.which(command[0]) is None:
            continue
        tried = True
        done = subprocess.run(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                              stdin=subprocess.DEVNULL, check=False)
        if done.returncode == 0 and any(folder.iterdir()):
            return
    if tried:
        raise SkinError(f"couldn't unpack {archive.name}")
    raise SkinError("unpacking this needs unrar, 7z or unar. Install one and try again")


# --- Converting a skin ---

def clean(path):
    return re.sub(r"/+", "/", path.replace("\\", "/")).strip("/").lower()


class Files:
    """Finds the materials in an unpacked skin, ignoring upper and lower case."""

    def __init__(self, folder, near):
        self.materials = {}
        base = Path(folder).resolve()
        found = []
        for path in sorted(base.rglob("*")):
            if path.is_symlink() or not path.is_file():
                continue
            relative = clean(str(path.relative_to(base)))
            match = re.search(r"(?:^|/)materials/(.+\.(?:vmt|vtf))$", relative)
            if match:
                prefix = relative[:match.start()]
                found.append((prefix != clean(near), len(prefix), match.group(1), path))
        for _, _, name, path in sorted(found, key=lambda item: item[:3]):
            self.materials.setdefault(name, path)

    def get(self, name, extension):
        name = clean(name)
        if name.startswith("materials/"):
            name = name[len("materials/"):]
        if name.endswith(extension):
            name = name[:-len(extension)]
        return self.materials.get(name + extension)


def read_string(data, offset):
    end = data.index(b"\0", offset)
    return data[offset:end].decode("latin-1")


def convert_model(source, files, slug, kind, out, shared):
    """Writes one model and its materials under their own path.

    Returns the model's path and how many materials came from the skin. "shared"
    keeps textures that both of a skin's models use from being copied twice.
    """
    data = bytearray(source.read_bytes())
    if len(data) < 408 or data[:4] != b"IDST":
        raise SkinError(f"{source.name} isn't a Source model")
    version, checksum = struct.unpack_from("<ii", data, 4)
    if not 44 <= version <= 49:
        raise SkinError(f"{source.name} is model version {version}, which CS:S can't load")

    model_dir = out / "models" / "tunghop" / slug
    model_dir.mkdir(parents=True, exist_ok=True)
    stem = source.name[:-4].lower()
    parts = {p.name.lower(): p for p in source.parent.iterdir() if p.is_file()}
    for extension in MODEL_PARTS:
        part = parts.get(stem + extension)
        if part is None:
            continue
        content = part.read_bytes()
        where = 8 if extension == ".vvd" else 16 if extension.endswith(".vtx") else None
        if where is not None and struct.unpack_from("<i", content, where)[0] != checksum:
            raise SkinError(f"{part.name} doesn't belong to {source.name}")
        (model_dir / (kind + extension)).write_bytes(content)
    if not (model_dir / f"{kind}.vvd").exists() or not (model_dir / f"{kind}.dx90.vtx").exists():
        raise SkinError(f"{source.name} is missing its .vvd or .dx90.vtx file")

    # Where the model looks for materials
    texture_count, texture_at, folder_count, folder_at = struct.unpack_from("<iiii", data, 204)
    folders = [read_string(data, struct.unpack_from("<i", data, folder_at + 4 * i)[0])
               for i in range(folder_count)]
    textures = []
    for i in range(texture_count):
        entry = texture_at + 64 * i
        textures.append(read_string(data, entry + struct.unpack_from("<i", data, entry)[0]))

    material_dir = f"models/tunghop/{slug}/{kind}"
    writer = MaterialWriter(files, material_dir, f"models/tunghop/{slug}/tex", out / "materials", shared)
    for texture in textures:
        for folder in folders:
            material = files.get(f"{folder}/{texture}", ".vmt")
            if material is not None:
                writer.add_material(material, clean(texture))
                break

    # Add the new folder as the first place to look. The old ones stay, because
    # skins often use the game's own hand textures.
    while len(data) % 4:
        data.append(0)
    name_at = len(data)
    data += (material_dir.replace("/", "\\") + "\\").encode("ascii") + b"\0"
    while len(data) % 4:
        data.append(0)
    table_at = len(data)
    data += struct.pack("<i", name_at)
    data += data[folder_at:folder_at + 4 * folder_count]
    struct.pack_into("<ii", data, 212, folder_count + 1, table_at)

    # The model's own name and length
    model = f"tunghop/{slug}/{kind}.mdl"
    struct.pack_into("<64s", data, 12, model.encode("ascii"))
    struct.pack_into("<i", data, 76, len(data))
    extra_at = struct.unpack_from("<i", data, 400)[0]
    if 0 < extra_at <= len(data) - 24:
        struct.pack_into("<i", data, extra_at + 20, 0)

    (model_dir / f"{kind}.mdl").write_bytes(data)
    return f"models/{model}", len(writer.materials)


class MaterialWriter:
    """Copies materials into a new folder and points them at their new textures."""

    def __init__(self, files, folder, texture_folder, out, textures):
        self.files, self.folder, self.out = files, folder, out
        self.texture_folder, self.textures = texture_folder, textures
        self.materials = {}

    def add_material(self, source, name):
        if source in self.materials:
            return self.materials[source]
        name = name[:-4] if name.endswith(".vmt") else name
        path = f"{self.folder}/{name}"
        self.materials[source] = path
        text = source.read_text("latin-1")
        text = re.sub(r'"([^"\r\n]*)"|([^\s{}"]+)', self.replace, text)
        target = self.out / f"{path}.vmt"
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, "latin-1")
        return path

    def replace(self, match):
        value = match.group(1) if match.group(1) is not None else match.group(2)
        if "/" not in value and "\\" not in value:
            return match.group(0)
        included = self.files.get(value, ".vmt") if value.lower().endswith(".vmt") else None
        if included is not None:
            return f'"materials/{self.add_material(included, "inc_" + Path(clean(value)).name)}.vmt"'
        texture = self.files.get(value, ".vtf")
        if texture is not None:
            return f'"{self.add_texture(texture)}"'
        return match.group(0)

    def add_texture(self, source):
        if source not in self.textures:
            stem = re.sub(r"[^a-z0-9_-]", "_", source.stem.lower())
            path, number = f"{self.texture_folder}/{stem}", 2
            while path in self.textures.values():
                path, number = f"{self.texture_folder}/{stem}_{number}", number + 1
            target = self.out / f"{path}.vtf"
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, target)
            self.textures[source] = path
        return self.textures[source]


def find_model(folder):
    """Finds the skin's first-person model, and the weapon it's for."""
    options = []
    for path in Path(folder).rglob("*"):
        name = path.name.lower()
        if path.is_file() and not path.is_symlink() and name.startswith("v_") and name.endswith(".mdl"):
            weapon = WEAPONS.get(name[2:-4])
            if weapon:
                options.append((len(path.parts), str(path).lower(), path, weapon))
    if not options:
        raise SkinError("there's no CS:S weapon model in this download")
    options.sort()
    if len(options) > 1:
        print(f"  This download has {len(options)} models. Using {options[0][2].relative_to(folder)}")
    return options[0][2], options[0][3]


def build(folder, slug, name):
    """Converts an unpacked skin and adds it to the list."""
    view, weapon = find_model(folder)
    relative = clean(str(view.relative_to(folder)))
    near = relative.rsplit("models/", 1)[0].strip("/")
    files = Files(folder, near)

    with tempfile.TemporaryDirectory(dir=SKINS) as temporary:
        out, shared = Path(temporary), {}
        view_path, used = convert_model(view, files, slug, "v", out, shared)
        if used == 0:
            print("  Note: it uses only the game's own textures.")
        world_path = "-"
        wanted = "w_" + view.name.lower()[2:]
        world = next((p for p in sorted(view.parent.iterdir()) if p.name.lower() == wanted), None)
        if world is not None:
            try:
                world_path, _ = convert_model(world, files, slug, "w", out, shared)
            except SkinError as error:
                print(f"  Skipped the model other players see: {error}")
        delete_files(slug)
        for top in ("models", "materials"):
            if (out / top).exists():
                shutil.copytree(out / top, SKINS / top, dirs_exist_ok=True)

    lines = [line for line in read_list() if line[1] != slug]
    lines.append([f"weapon_{weapon}", slug, name.replace("|", "/"), view_path, world_path])
    write_list(lines)
    size = sum(p.stat().st_size for p in skin_files(slug))
    print(f"  Added {name} ({weapon}, {size / 1048576:.1f} MB)")


# --- The list of skins ---

HEADER = """// Weapon skins in the !skins menu. get-skins.py adds and removes lines here.
// You can change a name or the order. Restart the server afterwards.
//
// Weapon | ID | Name | First-person model | Model other players see
"""


def read_list():
    if not LIST.exists():
        return []
    lines = [line.strip() for line in LIST.read_text("utf-8").splitlines()]
    rows = [[part.strip() for part in line.split("|")] for line in lines
            if line and not line.startswith("//")]
    return [row for row in rows if len(row) == 5]


def write_list(rows):
    LIST.parent.mkdir(parents=True, exist_ok=True)
    LIST.write_text(HEADER + "".join(" | ".join(row) + "\n" for row in rows), "utf-8")


def skin_folders(slug):
    return [root / part / "tunghop" / slug
            for root in (SKINS, SERVER) for part in ("models", "materials/models")]


def skin_files(slug):
    return [p for folder in skin_folders(slug)[:2] if folder.exists()
            for p in folder.rglob("*") if p.is_file()]


def delete_files(slug):
    for folder in skin_folders(slug):
        if folder.exists():
            shutil.rmtree(folder)


# --- Commands ---

def add_starter():
    print(f"Butterfly knives ({len(STARTER['skins'])} finishes)")
    archive = get_archive(STARTER["file"], STARTER["name"], STARTER["md5"])
    with tempfile.TemporaryDirectory() as temporary:
        base = Path(temporary) / "base"
        unpack(archive, base)
        for slug, name, finish in STARTER["skins"]:
            folder = Path(temporary) / slug
            shutil.copytree(base, folder)
            if finish:
                unpack(folder / finish, (folder / finish).parent)
            build(folder, slug, name)


def add_skin(mod_id, name=None):
    try:
        info = json.loads(fetch(API.format(mod_id)))
        files = info["_aFiles"]
        title = info["_sName"]
        game = info["_aGame"]["_sName"]
    except (KeyError, TypeError, ValueError) as error:
        raise SkinError("GameBanana didn't return a download for that number") from error
    if game != "Counter-Strike: Source":
        raise SkinError(f"{title} is for {game}, not Counter-Strike: Source")
    print(f"{title}: https://gamebanana.com/mods/{mod_id}")

    # A server changes a skin's files and sends them to players, so check
    # whether the author allows that.
    checklist = info.get("_aLicenseChecklist")
    allowed = json.dumps(checklist.get("yes") if isinstance(checklist, dict) else "").lower()
    if "modify" not in allowed or "redistribute" not in allowed:
        print("  Its author hasn't given general permission to change or share this skin,")
        print("  and a server does both. Check its page or ask the author first.")
        if input("  Do you have permission? [y/N] ").strip().lower() not in ("y", "yes"):
            raise SkinError("not added")

    file = files[0]
    if len(files) > 1:
        for number, item in enumerate(files, 1):
            print(f"  {number}. {item['_sFile']}  {item.get('_sDescription', '')}")
        answer = input("  Which file? [1] ").strip() or "1"
        if not answer.isdigit() or not 1 <= int(answer) <= len(files):
            raise SkinError("that isn't one of the files")
        file = files[int(answer) - 1]

    archive = get_archive(file["_idRow"], file["_sFile"], file["_sMd5Checksum"])
    with tempfile.TemporaryDirectory() as temporary:
        unpack(archive, temporary)
        build(Path(temporary), f"gb{mod_id}", name or title)


def main(args):
    SKINS.mkdir(parents=True, exist_ok=True)
    command = args[0] if args else ""
    if command == "starter" and len(args) == 1:
        add_starter()
    elif command == "add" and len(args) in (2, 3) and re.search(r"\d+/?$", args[1]):
        add_skin(re.search(r"(\d+)/?$", args[1]).group(1), args[2] if len(args) == 3 else None)
    elif command == "list" and len(args) == 1:
        for weapon, slug, name, *_ in read_list():
            size = sum(p.stat().st_size for p in skin_files(slug)) / 1048576
            print(f"{slug:24} {weapon[7:]:10} {size:6.1f} MB  {name}")
        return
    elif command == "remove" and len(args) == 2:
        rows = read_list()
        if args[1] not in [row[1] for row in rows]:
            raise SkinError(f"{args[1]} isn't in the list")
        delete_files(args[1])
        write_list([row for row in rows if row[1] != args[1]])
        print(f"Removed {args[1]}.")
    else:
        print(__doc__.strip())
        sys.exit(1)
    print("Restart the server to use the change.")


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except SkinError as problem:
        sys.exit(f"Error: {problem}")
    except KeyboardInterrupt:
        sys.exit("\nStopped.")
