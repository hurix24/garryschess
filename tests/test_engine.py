import lupa, time, sys, random, os

HERE = os.path.dirname(os.path.abspath(__file__))
ENGINE = os.path.join(os.path.dirname(HERE), 'lua', 'chess', 'sh_engine.lua')

rt = lupa.LuaRuntime(unpack_returned_tuples=True)
with open(ENGINE) as f:
    rt.execute(f.read())

rt.execute('''
function perft(eng, depth)
    if depth == 0 then return 1 end
    local moves = eng:legalMoves(eng.turn)
    if depth == 1 then return #moves end
    local sum = 0
    for _, m in ipairs(moves) do
        eng:makeMove(m)
        sum = sum + perft(eng, depth - 1)
        eng:unmakeMove()
    end
    return sum
end
''')

perft = rt.eval('perft')
New = rt.eval('Chess.new')
FromFEN = rt.eval('Chess.fromFEN')

cases = [
    ("startpos", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
     {1: 20, 2: 400, 3: 8902, 4: 197281}),
    ("kiwipete", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
     {1: 48, 2: 2039, 3: 97862}),
    ("pos3 (ep pins)", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1",
     {1: 14, 2: 191, 3: 2812, 4: 43238}),
    ("pos4 (promotions)", "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1",
     {1: 6, 2: 264, 3: 9467}),
    ("pos5", "rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R w KQ - 1 8",
     {1: 44, 2: 1486, 3: 62379}),
]

fail = 0
for name, fen, expected in cases:
    eng = FromFEN(fen)
    assert eng.toFEN(eng) == fen, f"FEN roundtrip mismatch: {eng.toFEN(eng)} != {fen}"
    for d, want in expected.items():
        t0 = time.time()
        got = perft(eng, d)
        dt = time.time() - t0
        ok = got == want
        if not ok:
            fail += 1
        print(f"{name} d{d}: got={got} want={want} {'OK' if ok else 'FAIL'} ({dt:.2f}s)")
        assert eng.toFEN(eng) == fen, "position corrupted after perft!"

# SAN sanity + full random game simulation
eng = New()
random.seed(42)
for i in range(300):
    st, wc = eng.getStatus(eng)
    if st != "ongoing":
        break
    moves = eng.legalMoves(eng, eng.turn)
    m = moves[random.randint(1, len(moves))]
    san = eng.moveToSAN(eng, m)
    if i < 12:
        print(f"move {i+1}: {san}")
    eng.makeMove(eng, m)

print("final status:", eng.getStatus(eng))
print("final FEN:", eng.toFEN(eng))
print("FAILURES:", fail)
sys.exit(1 if fail else 0)
