"""Print the existing TOML with a missing top-level subscription pin added."""
import sys
try:
    import tomllib
except ImportError:
    sys.exit("This needs Python 3.11 or newer (for its TOML reader); python3 here is older.")

source = sys.stdin.buffer.read()
try:
    config = tomllib.loads(source.decode("utf-8"))
except (UnicodeError, tomllib.TOMLDecodeError):
    sys.exit("Codex config is invalid TOML. Check it before installing.")
if "forced_login_method" not in config:
    sys.stdout.buffer.write(b'forced_login_method = "chatgpt"\n')
elif config["forced_login_method"] != "chatgpt":
    sys.exit("An existing Codex login policy conflicts with ChatGPT login. Check it before installing.")
sys.stdout.buffer.write(source)
