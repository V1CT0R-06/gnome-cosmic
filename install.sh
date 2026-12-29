#!/bin/sh
set -eu
cd "$(dirname "$0")"
umask 077
exec python3 - "$@" <<'PY'
import fcntl, hashlib, json, os, platform, re, shutil, stat, subprocess, sys, tempfile
from pathlib import Path

args = sys.argv[1:]
if args not in ([], ['--rollback'], ['--check'], ['--rollback','--check']):
    sys.exit('Usage: ./install.sh [--check] or ./rollback.sh [--check]')
undo = '--rollback' in args
check = '--check' in args
if sys.version_info < (3,10):
    sys.exit('Python 3.10+ required.')
if os.getuid() == 0:
    sys.exit('Run as your COSMIC user, without sudo.')

home = Path.home()
root = Path(os.getenv('XDG_CONFIG_HOME') or home/'.config')/'cosmic'
data = Path(os.getenv('XDG_DATA_HOME') or home/'.local/share')
package = 'cosmic-applet-hot-corner'
app = 'io.github.lethevimlet.CosmicAppletHotCorner'
binary = home/'.local/bin'/package
desktop = data/'applications'/(app+'.desktop')
icons = data/'icons/hicolor/scalable/apps'
assets = [binary, desktop] + [icons/(app+s+'.svg') for s in ('','-on-symbolic','-off-symbolic')]
def digest(value):
    return hashlib.sha256(value).hexdigest()

def build(directory):
    subprocess.run(['sh','-ec',r"""
    set -eu
    dir=$1
    rev=83ec86c3ee047468f93e8ba55771162af2b0435a
    cd "$dir"
    git init -q
    git fetch -q --depth=1 https://github.com/lethevimlet/cosmic-applets.git "$rev"
    git checkout -q --detach "$rev"
    export CARGO_HOME="$dir/cargo" CARGO_TARGET_DIR="$dir/target"
    if ! command -v cargo >/dev/null || ! command -v rustc >/dev/null; then
        export RUSTUP_HOME="$dir/rustup"
        url=https://static.rust-lang.org/rustup/dist/x86_64-unknown-linux-gnu/rustup-init
        curl -fsSLo rustup-init "$url"
        curl -fsSLo checksum "$url.sha256"
        sha256sum -c checksum
        chmod 700 rustup-init
        ./rustup-init -q -y --no-modify-path --profile minimal --default-toolchain stable
        export PATH="$CARGO_HOME/bin:$PATH"
    fi
    nice -n 10 cargo build --quiet --locked --release -j 2 -p cosmic-applet-hot-corner
    """, 'build', str(directory)], check=True)
    source = directory/package/'data'
    result = {binary:(directory/'target/release'/package).read_bytes(),
              desktop:(source/desktop.name).read_bytes().replace(b'@EXEC@',os.fsencode(binary))}
    for path in assets[2:]:
        result[path] = (source/'icons/hicolor/scalable/apps'/path.name).read_bytes()
    return result

def read(path):
    if path.is_symlink() or path.resolve()!=path:
        sys.exit(f'Unexpected symlink: {path}')
    return path.read_bytes() if path.exists() else None

def setting(key, default=''):
    raw = read(root/key)
    if raw is None:
        raw = read(Path('/usr/share/cosmic')/key)
    return raw.decode() if raw is not None else default

def dark_theme():
    from urllib.request import urlopen
    rev = 'c066dacba37704c38c6a71cc58d9e5191099dced'
    url = f'https://raw.githubusercontent.com/CodePolygon/cosmic-themes/{rev}/GNOME/GNOME%20Adwaita%20Dark.ron'
    with urlopen(url,timeout=30) as response:
        raw = response.read(65536)
    if digest(raw) != 'ba76c9935a2fe1204c6e3977ca812f0cabaeee405dc618fc937de0d2bb310f3f':
        sys.exit('Unexpected CodePolygon theme checksum.')

    # Import in isolation. COSMIC also writes wallpapers and other theme bundles.
    mode = 'com.system76.CosmicTheme.Mode/v1/'
    active = 'Dark' if setting(mode+'is_dark','true').strip()=='true' else 'Light'
    source = f'com.system76.CosmicTheme.{active}/v2/'
    theme = {}
    with tempfile.TemporaryDirectory() as tmp:
        env = dict(HOME=tmp, XDG_CONFIG_HOME=tmp+'/.config', PATH=os.environ['PATH'],
                   LANG='en_US.UTF-8', DBUS_SESSION_BUS_ADDRESS='unix:path=/nonexistent')
        path = Path(tmp)/'dark.ron'
        path.write_text(raw.decode().replace('name: "cosmic-dark"', 'name: "GNOME Adwaita Dark"'))
        subprocess.run(['cosmic-settings','appearance','import',path],env=env,check=True,stdout=subprocess.DEVNULL)
        generated = Path(tmp)/'.config/cosmic'
        keep = ('corner_radii','spacing','gaps','cursor_theme','mono_font','font','icon_theme')
        for component in ('Dark.Builder','Dark'):
            prefix = f'com.system76.CosmicTheme.{component}/v2/'
            for item in sorted((generated/prefix).iterdir()):
                theme[prefix+item.name] = (setting(source+item.name,item.read_text())
                                           if item.name in keep else item.read_text())
        if theme.get('com.system76.CosmicTheme.Dark/v2/name') != '"GNOME Adwaita Dark"':
            sys.exit('COSMIC could not import GNOME Adwaita Dark.')
        if shutil.which('fc-list'):
            families = subprocess.check_output(['fc-list',':','family'],env=env,text=True)
            available = set(families.replace(',', '\n').splitlines())
            for family in ('Adwaita Sans','Cantarell'):
                if family in available:
                    for k in theme:
                        if k.endswith('/font'):
                            theme[k] = re.sub(r'family: "[^"]*"',f'family: "{family}"',theme[k])
                    break
    if Path('/usr/share/icons/Adwaita/index.theme').is_file():
        for k in theme:
            if k.endswith('/icon_theme'):
                theme[k] = '"Adwaita"'
        theme['com.system76.CosmicTk/v1/icon_theme'] = '"Adwaita"'
    if setting(mode+'auto_switch').strip()=='true':
        theme[mode+'auto_switch'] = 'false'
    theme[mode+'is_dark'] = 'true'
    return theme

def check_version():
    if platform.machine() != 'x86_64' or not shutil.which('dpkg-query'):
        sys.exit('Requires x86-64 Linux with dpkg and COSMIC 1.12.x.')
    for pkg in ('cosmic-panel','cosmic-settings','cosmic-workspaces','cosmic-applets'):
        query = subprocess.run(['dpkg-query','-W','-f=${db:Status-Status} ${Version}',pkg],
                               text=True,capture_output=True)
        if query.returncode or not re.match(r'installed (?:\d+:)?1\.12\.\d+',query.stdout):
            sys.exit(f'Unsupported or missing {pkg}. Requires COSMIC 1.12.x.')
    if not shutil.which('cosmic-comp'):
        sys.exit('Missing cosmic-comp.')
    print('COSMIC 1.12.x detected.')

# Read the simple string arrays produced by COSMIC. Reject unfamiliar layouts.
def strings(value):
    try:
        items = json.loads(re.sub(r',\s*\]',']',value))
    except ValueError:
        sys.exit('Unsupported COSMIC list. No changes made.')
    if not isinstance(items,list) or not all(isinstance(item,str) for item in items):
        sys.exit('Expected a list of COSMIC identifiers.')
    return items

def plugins(value, wings):
    if value.strip()=='None':
        return [[],[]] if wings else [[]]
    pattern = r'Some\s*\(\s*\(\s*(\[.*?\])\s*,\s*(\[.*?\])\s*,?\s*\)\s*\)' if wings else r'Some\s*\(\s*(\[.*?\])\s*\)'
    match = re.fullmatch(pattern,value.strip(),re.S)
    if not match:
        sys.exit('Unrecognised applet layout. No changes made.')
    return [strings(group) for group in match.groups()]

def preserve_applets(profile):
    targets = {key:plugins(value,key.endswith('/plugins_wings')) for key,value in
               profile.items() if '/plugins_' in key}
    managed = {item for groups in targets.values() for group in groups for item in group}
    managed.update('com.system76.Cosmic'+name for name in
                   ('PanelLauncherButton','AppletTiling','AppletMinimize'))
    for key,groups in targets.items():
        current = plugins(setting(key,'None'),key.endswith('/plugins_wings'))
        for target,existing in zip(groups,current):
            target.extend(item for item in existing if item not in managed and item not in target)
        if groups == current:
            profile[key] = setting(key,'None')
        else:
            body = ', '.join(json.dumps(group,ensure_ascii=False) for group in groups)
            profile[key] = f'Some(({body}))' if len(groups)==2 else f'Some({body})'

# Append only missing bindings. Leave custom actions and their arguments verbatim.
binding = re.compile(r'\(\s*modifiers\s*:\s*\[([^\]]*)\]\s*,?\s*'
                     r'(?:key\s*:\s*(?:Some\()?"([^"]+)"\)?\s*,?)?\s*\)\s*:')
def signature(match):
    return (frozenset(re.findall(r'\w+',match[1].lower())),(match[2] or '').lower())

def shortcuts(current):
    text = current.strip()
    if not (text.startswith('{') and text.endswith('}')):
        sys.exit('Unrecognised shortcut map.')
    # Skip quoted commands and line comments when counting binding records.
    bare = re.sub(r'"(?:\\.|[^"\\])*"|//[^\n]*','',text)
    existing = list(binding.finditer(text))
    if (len(existing)!=len(re.findall(r'\bmodifiers\s*:',bare))
            or (not existing and bare[1:-1].strip()) or '/*' in bare):
        sys.exit('Unsupported custom shortcut format. Nothing changed.')
    used = {signature(m) for m in existing}
    lines = Path('config/shortcuts.ron').read_text().strip()[1:-1].splitlines()
    if shutil.which('gtk-launch'):
        pins = strings(setting('com.system76.CosmicAppList/v1/favorites','[]'))
        for i,pin in enumerate(pins[:9],1):
            if re.fullmatch(r'[A-Za-z0-9_][A-Za-z0-9._-]*',pin):
                lines.append(f'    (modifiers: [Super], key: "{i}"): Spawn("gtk-launch {pin}"),')
    added = []
    for line in lines:
        if not line.strip():
            continue
        match = binding.match(line.strip())
        if not match:
            sys.exit('Invalid profile shortcut.')
        key = signature(match)
        if key not in used:
            added.append(line)
            used.add(key)
    if not added:
        return current
    prefix = text[:-1].rstrip()
    if existing and not bare[:-1].rstrip().endswith(','):
        prefix += '\n,'
    return prefix+'\n'+'\n'.join(added)+'\n}'

def make_profile():
    profile = json.loads(Path('config/desktop.json').read_text())
    preserve_applets(profile)
    key = 'com.system76.CosmicComp/v1/workspaces'
    current = setting(key)
    if current:
        for field in ('workspace_layout','action_on_typing','workspace_wraparound'):
            pattern = rf'\b{field}\s*:\s*\w+'
            current,count = re.subn(pattern,re.search(pattern,profile[key])[0],current)
            if count!=1:
                sys.exit('Unsupported workspace format. No changes made.')
        profile[key] = current
    key = 'com.system76.CosmicSettings.Shortcuts/v1/custom'
    profile[key] = shortcuts(setting(key,'{}'))
    corner = 'io.github.lethevimlet.CosmicWorkspacesGestures/v1/hot_corner'
    if (root/corner).exists():
        profile[corner] = 'true'
    return profile

if not undo:
    check_version()

# A project copy on another machine must never restore this user's settings.
key = digest(Path('/etc/machine-id').read_bytes()+os.fsencode(home))[:20]
backup = Path.cwd()/'backup'
record = backup/(key+'.json')
theme_record = backup/(key+'.theme.json')
if backup.is_symlink() or record.is_symlink() or theme_record.is_symlink():
    sys.exit('Refusing to use a symlinked backup.')
if not check and (not undo or backup.exists()):
    backup.mkdir(exist_ok=True)
    lock = os.open(backup,os.O_RDONLY)
    fcntl.flock(lock,fcntl.LOCK_EX | fcntl.LOCK_NB)
state = json.loads(record.read_text()) if record.exists() else None
appearance = json.loads(theme_record.read_text()) if theme_record.exists() else None
if appearance and not state:
    sys.exit('Missing desktop rollback record.')
if undo and not state:
    print('No installation recorded for this user.')
    sys.exit(0)

wings = 'com.system76.CosmicPanel.Panel/v1/plugins_wings'
profile = state['after'] if state else make_profile()
desktop_keys = set(profile)
theme = appearance['after'] if appearance else ({} if undo else dark_theme())
profile = {**profile, **theme}
old = dict(state['before']) if state else {}
if appearance:
    old.update(appearance['before'])

# Preflight every managed key before building or changing files.
settings = {}
for name,value in profile.items():
    path = root/name
    if '..' in Path(name).parts or Path(name).is_absolute():
        sys.exit('Invalid configuration path')
    raw = read(path)
    current = raw.decode() if raw is not None else None
    if name not in old:
        old[name] = current
    if old[name] == value:
        continue
    if current not in (old[name],value):
        sys.exit(f'Local edit preserved. Review {path}')
    target = old[name] if undo else value
    if target != current:
        settings[path] = (raw,target.encode() if target is not None else None)
if root/wings in settings:
    if undo:
        settings = {root/wings:settings[root/wings], **settings}
    else:
        settings[root/wings] = settings.pop(root/wings)

present = {p:read(p) for p in assets}
owned = state['owned'] if state else {}
if not state and any(v is not None for v in present.values()):
    if any(v is None for v in present.values()) or os.fsencode(binary) not in present[desktop] or not os.access(binary,os.X_OK):
        sys.exit('Incomplete or different Hot Corner installation. No files replaced.')
if state:
    for path,raw in present.items():
        if path.name in owned and raw is not None and digest(raw)!=owned[path.name]:
            sys.exit(f'Edited applet file preserved: {path}')
        if not undo and raw is None:
            sys.exit(f'Missing applet file: {path}. Roll back before reinstalling.')
needs_build = not undo and not state and present[binary] is None
print(len(settings),'settings to restore.' if undo else 'settings to install.',
      'Build Hot Corner.' if needs_build else 'Remove owned Hot Corner files.' if undo and owned else 'Keep Hot Corner.')
if check:
    sys.exit(0)

# Keep the original snapshot until the final removal succeeds.
changes = {}
if needs_build:
    print('Building Hot Corner from its pinned upstream revision.',flush=True)
    with tempfile.TemporaryDirectory(prefix='cosmic-corner-') as tmp:
        built = build(Path(tmp))
    owned = {p.name:digest(raw) for p,raw in built.items()}
    changes = {p:(None,raw) for p,raw in built.items()}
def snapshot(keys, **extra):
    changed = [k for k in profile if k in keys and profile[k]!=old[k]]
    return json.dumps(dict(before={k:old[k] for k in changed},
                           after={k:profile[k] for k in changed},**extra),indent=2).encode()

# Upgrading an existing profile must leave its original rollback record intact.
if not appearance and not undo:
    changes = {theme_record:(None,snapshot(theme)), **changes}
if not state:
    changes = {record:(None,snapshot(desktop_keys,owned=owned)), **changes}
changes.update(settings)
if undo:
    for path,raw in present.items():
        if path.name in owned and raw is not None:
            changes[path] = (raw,None)
    if appearance:
        changes[theme_record] = (read(theme_record),None)
    changes[record] = (read(record),None)

def write(path,content,mode):
    if content is None:
        path.unlink()
        return
    path.parent.mkdir(parents=True,exist_ok=True)
    tmp = tempfile.NamedTemporaryFile(dir=path.parent,delete=False)
    try:
        with tmp:
            tmp.write(content)
            os.fchmod(tmp.fileno(),mode)
        os.replace(tmp.name,path)
    finally:
        Path(tmp.name).unlink(missing_ok=True)

done = []
try:
    for path,(before,after) in changes.items():
        if read(path)!=before:
            sys.exit(f'Changed during installation: {path}')
        mode = stat.S_IMODE(path.stat().st_mode) if before is not None else (
            0o755 if path==binary else 0o644 if path in assets else 0o600)
        write(path,after,mode)
        done.append((path,before,mode))
except BaseException:
    for path,before,mode in reversed(done):
        write(path,before,mode)
    raise
PY
