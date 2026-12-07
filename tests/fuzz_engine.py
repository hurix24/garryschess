import lupa, chess, random, sys, os

HERE = os.path.dirname(os.path.abspath(__file__))
ENGINE = os.path.join(os.path.dirname(HERE), 'lua', 'chess', 'sh_engine.lua')

rt = lupa.LuaRuntime(unpack_returned_tuples=True)
rt.execute(open(ENGINE).read())
New = rt.eval('Chess.new')

def our_legal(eng, color):
    mv = eng.legalMoves(eng, color)
    return [mv[i] for i in range(1, len(mv) + 1)]

def sq_name(sq):
    return chr(97 + (sq - 1) % 8) + str((sq - 1) // 8 + 1)

def move_uci(m):
    s = sq_name(m['from']) + sq_name(m['to'])
    if m['promotion']:
        s += m['promotion'].lower()
    return s

def our_board_fen(board):
    # board: 64 chars, index 0 = a1
    rows = []
    for rank in range(8, 0, -1):
        row = ''
        empty = 0
        for file in range(1, 9):
            ch = board[(rank - 1) * 8 + (file - 1)]
            if ch == '.':
                empty += 1
            else:
                if empty:
                    row += str(empty); empty = 0
                row += ch
        if empty:
            row += str(empty)
        rows.append(row)
    return '/'.join(rows)

def our_ep_legal(eng, color):
    for m in our_legal(eng, color):
        if m['ep']:
            return True
    return False

random.seed(1234)
games = 0
for g in range(30):
    b = chess.Board()
    e = New()
    for ply in range(160):
        if b.is_game_over(claim_draw=True):
            break
        color = 'white' if b.turn else 'black'
        moves = list(b.legal_moves)
        m = random.choice(moves)
        uci = m.uci()
        mv = None
        for x in our_legal(e, color):
            if move_uci(x) == uci:
                mv = x
                break
        if mv is None:
            print("MISSING MOVE", uci, b.fen()); sys.exit(1)
        san = e.moveToSAN(e, mv)
        b.push(m)
        e.makeMove(e, mv)
        st = e.getState(e)
        ours = (our_board_fen(st['board']), 'w' if st['turn'] == 'white' else 'b',
                st['castling'] if st['castling'] != '' else '-',
                st['halfmove'], st['fullmove'])
        refs = (b.board_fen(), 'w' if b.turn else 'b', b.castling_xfen(),
                b.halfmove_clock, b.fullmove_number)
        if ours != refs:
            print("DIVERGED game", g, "ply", ply, "move", uci)
            print("ours:", ours)
            print("ref :", refs)
            sys.exit(1)
        # ep comparison (only when a legal ep capture exists)
        py_ep = (b.ep_square + 1) if b.has_legal_en_passant() else 0
        our_ep = st['ep'] if our_ep_legal(e, color == 'white' and 'black' or 'white') else 0
        if py_ep != our_ep:
            print("EP DIVERGED game", g, "ply", ply, "move", uci, "py", py_ep, "our", our_ep)
            print(b.fen())
            sys.exit(1)
    games += 1
    # compare game result detection
    st, wc = e.getStatus(e)
    if b.is_checkmate():
        if st != 'checkmate':
            print("checkmate mismatch", b.fen()); sys.exit(1)
    elif b.is_stalemate():
        if st != 'stalemate':
            print("stalemate mismatch", b.fen()); sys.exit(1)
    elif b.is_insufficient_material():
        if st != 'material':
            print("material mismatch", b.fen()); sys.exit(1)

print("OK: fuzz passed,", games, "games")
