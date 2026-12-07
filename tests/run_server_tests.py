import lupa, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

rt = lupa.LuaRuntime(unpack_returned_tuples=True)

chunks = [
    ('mock', os.path.join(HERE, 'test_server_mock.lua')),
    ('engine', os.path.join(ROOT, 'lua', 'chess', 'sh_engine.lua')),
    ('server', os.path.join(ROOT, 'lua', 'chess', 'sv_chess.lua')),
    ('test', os.path.join(HERE, 'test_server.lua')),
]

for name, path in chunks:
    with open(path, encoding='utf-8') as f:
        src = f.read()
    try:
        rt.execute(src)
    except Exception as e:
        print(f"ОШИБКА в блоке {name}: {e}")
        sys.exit(1)

print("OK")
