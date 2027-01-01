/-!
# Editor de línea

Modelo de `Editor` en `src/ui/line_editor.zig`, byte a byte. El resultado principal es
`feed_inv`: con cualquier secuencia de teclas el texto es UTF-8 válido, cabe en el búfer y el
cursor está entre dos caracteres.
-/
namespace Editor

abbrev Texto := List Nat

/-- `max_line - 1`: lo que admite la línea. -/
def maxTexto : Nat := 1023

/-! ## UTF-8 -/

/-- `isContinuation`. -/
def esCont (c : Nat) : Bool := decide (0x80 ≤ c ∧ c < 0xc0)

/-- `std.unicode.utf8ByteSequenceLength`. -/
def longitud (c : Nat) : Option Nat :=
  if c < 0x80 then some 1 else if c < 0xc0 then none else if c < 0xe0 then some 2
  else if c < 0xf0 then some 3 else if c < 0xf8 then some 4 else none

/-- Un carácter bien formado (tabla 3-7 de Unicode): sin formas largas, sustitutos ni valores
mayores que U+10FFFF. -/
def esUtf8 : Texto → Bool
  | [a] => decide (a < 0x80)
  | [a, b] => decide (0xc2 ≤ a ∧ a < 0xe0) && esCont b
  | [a, b, c] => decide (0xe0 ≤ a ∧ a < 0xf0 ∧ (a = 0xe0 → 0xa0 ≤ b) ∧ (a = 0xed → b < 0xa0)) &&
      esCont b && esCont c
  | [a, b, c, d] =>
      decide (0xf0 ≤ a ∧ a < 0xf5 ∧ (a = 0xf0 → 0x90 ≤ b) ∧ (a = 0xf4 → b < 0x90)) &&
      esCont b && esCont c && esCont d
  | _ => false

/-- Una sucesión de caracteres bien formados. -/
inductive Valido : Texto → Prop
  | nil : Valido []
  | cons {c s : Texto} : esUtf8 c = true → Valido s → Valido (c ++ s)

/-- La posición `k` está entre dos caracteres de un texto válido. -/
def Frontera (s : Texto) (k : Nat) : Prop :=
  k ≤ s.length ∧ Valido (s.take k) ∧ Valido (s.drop k)

theorem forma {c : Texto} (h : esUtf8 c = true) :
    ∃ a t, c = a :: t ∧ esCont a = false ∧ (∀ x ∈ t, esCont x = true) ∧ (a < 0x80 → t = []) ∧
      longitud a = some c.length := by
  unfold esUtf8 at h
  split at h <;> simp [esCont] at h
  all_goals refine ⟨_, _, rfl, ?_, ?_, ?_, ?_⟩
  all_goals simp [esCont, longitud]
  all_goals (repeat' split) <;> (try simp) <;> omega

theorem ascii {c : Nat} (h : c < 0x80) : esUtf8 [c] = true := by simp [esUtf8, h]

theorem Valido.append {a b : Texto} (ha : Valido a) (hb : Valido b) : Valido (a ++ b) := by
  induction ha with
  | nil => exact hb
  | cons h _ ih => rw [List.append_assoc]; exact .cons h ih

theorem Valido.uno {c : Texto} (h : esUtf8 c = true) : Valido c := by
  simpa using Valido.cons h .nil

theorem Valido.ascii : ∀ {s : Texto}, (∀ x ∈ s, x < 0x80) → Valido s
  | [], _ => .nil
  | c :: s, h => .cons (c := [c]) (Editor.ascii (h c (by simp)))
      (Valido.ascii (fun x hx => h x (List.mem_cons_of_mem _ hx)))

theorem Frontera.valido {s : Texto} {k : Nat} (h : Frontera s k) : Valido s := by
  simpa using h.2.1.append h.2.2

theorem frontera_cero {s : Texto} (h : Valido s) : Frontera s 0 :=
  ⟨Nat.zero_le _, .nil, by simpa using h⟩

theorem frontera_fin {s : Texto} (h : Valido s) : Frontera s s.length :=
  ⟨Nat.le_refl _, by simpa using h, by simpa using Valido.nil⟩

theorem Frontera.antepone {c s : Texto} {k : Nat} (hc : esUtf8 c = true) (h : Frontera s k) :
    Frontera (c ++ s) (c.length + k) := by
  refine ⟨by simp; exact h.1, ?_, ?_⟩
  · rw [List.take_length_add_append]; exact .cons hc h.2.1
  · rw [List.drop_length_add_append]; exact h.2.2

theorem getD_der (c s : Texto) (j : Nat) : (c ++ s).getD (c.length + j) 0 = s.getD j 0 := by
  rw [List.getD_eq_getElem?_getD, List.getElem?_append_right (Nat.le_add_right _ _),
    Nat.add_sub_cancel_left, List.getD_eq_getElem?_getD]

/-- Donde no empieza un byte de continuación hay una frontera. -/
theorem corte {s : Texto} (h : Valido s) :
    ∀ k ≤ s.length, k = 0 ∨ esCont (s.getD k 0) = false → Frontera s k := by
  induction h with
  | nil =>
    intro k hk _
    have : k = 0 := by simpa using hk
    subst this; exact frontera_cero .nil
  | @cons c s hc hs ih =>
    intro k hk h
    rcases Nat.eq_zero_or_pos k with rfl | h0
    · exact frontera_cero (.cons hc hs)
    · by_cases hlt : k < c.length
      · exfalso
        obtain ⟨a, t, rfl, _, ht, _⟩ := forma hc
        obtain ⟨k, rfl⟩ : ∃ k', k = k' + 1 := ⟨k - 1, by omega⟩
        have hk' : k < t.length := by simpa using hlt
        have e : ((a :: t) ++ s).getD (k + 1) 0 = t[k] := by
          simp [List.getD_eq_getElem?_getD, List.getElem?_append_left hk',
            List.getElem?_eq_getElem hk']
        rw [e, ht _ (List.getElem_mem hk')] at h
        simp at h
      · obtain ⟨j, rfl⟩ : ∃ j, k = c.length + j := ⟨k - c.length, by omega⟩
        refine (ih j (by simpa using hk) (.inr ?_)).antepone hc
        rcases h with h | h
        · omega
        · rwa [getD_der] at h

/-- Detrás de un byte ASCII hay una frontera. -/
theorem tras_ascii {s : Texto} (h : Valido s) :
    ∀ k < s.length, s.getD k 0 < 0x80 → Frontera s (k + 1) := by
  induction h with
  | nil => intro k hk; simp at hk
  | @cons c s hc hs ih =>
    intro k hk h
    by_cases hlt : k < c.length
    · obtain ⟨a, t, rfl, _, ht, h1, _⟩ := forma hc
      cases k with
      | zero =>
        have ha : a < 0x80 := by simpa using h
        have := h1 ha; subst this
        exact (frontera_cero hs).antepone hc
      | succ k =>
        exfalso
        have hk' : k < t.length := by simpa using hlt
        have e : ((a :: t) ++ s).getD (k + 1) 0 = t[k] := by
          simp [List.getD_eq_getElem?_getD, List.getElem?_append_left hk',
            List.getElem?_eq_getElem hk']
        have := ht _ (List.getElem_mem hk')
        rw [e] at h
        simp [esCont] at this
        omega
    · obtain ⟨j, rfl⟩ : ∃ j, k = c.length + j := ⟨k - c.length, by omega⟩
      rw [Nat.add_assoc]
      refine (ih j (by simpa using hk) ?_).antepone hc
      rwa [getD_der] at h

/-! ## Bucles que recorren la línea -/

/-- `while (i > 0 and f(i)) i -= 1`. -/
def retrocede (f : Nat → Bool) : Nat → Nat
  | 0 => 0
  | i + 1 => if f (i + 1) then retrocede f i else i + 1

/-- `while (i < fin and f(i)) i += 1`, con `n = fin - i`. -/
def avanza (f : Nat → Bool) : Nat → Nat → Nat
  | 0, i => i
  | n + 1, i => if f i then avanza f n (i + 1) else i

theorem retrocede_spec (f : Nat → Bool) : ∀ i,
    retrocede f i ≤ i ∧ (retrocede f i = 0 ∨ f (retrocede f i) = false)
  | 0 => ⟨Nat.le_refl _, .inl rfl⟩
  | i + 1 => by
    have ih := retrocede_spec f i
    rw [retrocede]; split
    · exact ⟨by omega, ih.2⟩
    · next h => exact ⟨Nat.le_refl _, .inr (by simpa using h)⟩

theorem avanza_spec (f : Nat → Bool) : ∀ n i,
    i ≤ avanza f n i ∧ avanza f n i ≤ i + n ∧
      (avanza f n i = i + n ∨ f (avanza f n i) = false)
  | 0, i => ⟨Nat.le_refl _, Nat.le_refl _, .inl rfl⟩
  | n + 1, i => by
    have ih := avanza_spec f n (i + 1)
    rw [avanza]; split
    · refine ⟨by omega, by omega, ?_⟩
      rcases ih.2.2 with h | h
      · exact .inl (by omega)
      · exact .inr h
    · next h => exact ⟨Nat.le_refl _, by omega, .inr (by simpa using h)⟩

def anterior (s : Texto) (i : Nat) : Nat := retrocede (fun j => esCont (s.getD j 0)) (i - 1)

def siguiente (s : Texto) (i : Nat) : Nat :=
  if s.length ≤ i then s.length
  else avanza (fun j => esCont (s.getD j 0)) (s.length - (i + 1)) (i + 1)

theorem getD_fin (s : Texto) {k : Nat} (h : s.length ≤ k) : s.getD k 0 = 0 := by
  simp [List.getD_eq_getElem?_getD, List.getElem?_eq_none h]

theorem anterior_frontera {s : Texto} {i : Nat} (h : Valido s) (hi : i ≤ s.length) :
    Frontera s (anterior s i) ∧ anterior s i ≤ i := by
  have hs := retrocede_spec (fun j => esCont (s.getD j 0)) (i - 1)
  exact ⟨corte h _ (by unfold anterior; omega) hs.2, by unfold anterior; omega⟩

theorem siguiente_frontera {s : Texto} {i : Nat} (h : Valido s) (hi : i ≤ s.length) :
    Frontera s (siguiente s i) ∧ i ≤ siguiente s i := by
  rw [siguiente]; split
  · exact ⟨frontera_fin h, hi⟩
  · have hs := avanza_spec (fun j => esCont (s.getD j 0)) (s.length - (i + 1)) (i + 1)
    refine ⟨corte h _ (by omega) (.inr ?_), by omega⟩
    rcases hs.2.2 with e | e
    · rw [e, getD_fin s (by omega)]; rfl
    · exact e

/-! ## Estado -/

/-- Búsqueda con Ctrl-R. `hallado` es la línea del historial y la posición en ella. -/
structure Busqueda where
  query : Texto := []
  hallado : Option (Nat × Nat) := none
  fallida : Bool := false

inductive Modo | normal | esc | csi | ss3

structure Estado where
  buf : Texto := []
  cursor : Nat := 0
  pos : Nat
  borrador : Texto := []
  modo : Modo := .normal
  params : Texto := []
  parcial : Texto := []
  busqueda : Option Busqueda := none

/-- Lo que no cambia mientras se edita: el historial y los candidatos (ya ordenados) que da el
completador para un prefijo, cada uno con si se llama con paréntesis. -/
structure Entorno where
  historial : List Texto
  candidatos : Texto → List (Texto × Bool)

def inicial (H : Entorno) : Estado := { pos := H.historial.length }

/-! ## Edición -/

def mueve (e : Estado) (p : Nat) : Estado := { e with cursor := p }

/-- `killRange`. -/
def borra (e : Estado) (a b : Nat) : Estado :=
  if b ≤ a then e else { e with buf := e.buf.take a ++ e.buf.drop b, cursor := a }

/-- `insertSlice`: inserta lo que quepa. -/
def inserta (e : Estado) (t : Texto) : Estado :=
  let t := t.take (maxTexto - e.buf.length)
  { e with buf := e.buf.take e.cursor ++ t ++ e.buf.drop e.cursor, cursor := e.cursor + t.length }

/-- `gather`: lo que queda pendiente y, si se ha completado, el carácter. -/
def junta (parcial : Texto) (c : Nat) : Texto × Option Texto :=
  let p := parcial ++ [c]
  match longitud (p.headD 0) with
  | none => ([], none)
  | some n => if p.length < n then (p, none) else ([], if esUtf8 p then some p else none)

/-- `typed`. -/
def teclea (e : Estado) (c : Nat) : Estado :=
  match junta e.parcial c with
  | (p, none) => { e with parcial := p }
  | (p, some ch) =>
    if maxTexto < e.buf.length + ch.length then { e with parcial := p }
    else inserta { e with parcial := p } ch

def esAlfa (c : Nat) : Bool := decide ((65 ≤ c ∧ c ≤ 90) ∨ (97 ≤ c ∧ c ≤ 122))
def esIdent (c : Nat) : Bool := esAlfa c || decide ((48 ≤ c ∧ c ≤ 57) ∨ c = 95)
def esPalabra (c : Nat) : Bool := esIdent c || decide (0x80 ≤ c)
def minuscula (c : Nat) : Nat := if 65 ≤ c ∧ c ≤ 90 then c + 32 else c

def palabraIzq (e : Estado) : Nat :=
  retrocede (fun i => esPalabra (e.buf.getD (i - 1) 0))
    (retrocede (fun i => !esPalabra (e.buf.getD (i - 1) 0)) e.cursor)

def palabraDer (e : Estado) : Nat :=
  let i := avanza (fun i => !esPalabra (e.buf.getD i 0)) (e.buf.length - e.cursor) e.cursor
  avanza (fun i => esPalabra (e.buf.getD i 0)) (e.buf.length - i) i

/-- Cuántos bytes iniciales comparten, sin distinguir mayúsculas. -/
def comun : Texto → Texto → Nat
  | a :: s, b :: t => if minuscula a = minuscula b then comun s t + 1 else 0
  | _, _ => 0

/-- `complete`. -/
def completa (H : Entorno) (e : Estado) : Estado :=
  let ini := retrocede (fun i => esIdent (e.buf.getD (i - 1) 0)) e.cursor
  if ini = e.cursor || !esAlfa (e.buf.getD ini 0) then e
  else
    let escrito := e.cursor - ini
    match H.candidatos ((e.buf.take e.cursor).drop ini) with
    | [] => e
    | [(n, llamada)] =>
      let e := inserta e (n.drop escrito)
      if llamada && e.buf.getD e.cursor 0 != 40 then inserta e [40] else e
    | (n, _) :: r =>
      let largo := r.foldl (fun m c => min m (comun n c.1)) n.length
      inserta e ((n.take largo).drop escrito)

/-! ## Historial -/

/-- `historyLine`. -/
def recorta (t : Texto) : Texto :=
  if t.length ≤ maxTexto then t
  else t.take (retrocede (fun j => esCont (t.getD j 0)) maxTexto)

def linea (H : Entorno) (p : Nat) : Texto := recorta (H.historial.getD p [])

def carga (e : Estado) (t : Texto) : Estado := { e with buf := t, cursor := t.length }

/-- `goToHistory`. -/
def irA (H : Entorno) (e : Estado) (p : Nat) : Estado :=
  carga { e with borrador := if e.pos = H.historial.length then e.buf else e.borrador, pos := p }
    (linea H p)

def subir (H : Entorno) (e : Estado) : Estado := if e.pos = 0 then e else irA H e (e.pos - 1)

def bajar (H : Entorno) (e : Estado) : Estado :=
  if H.historial.length ≤ e.pos then e
  else
    let e := { e with pos := e.pos + 1 }
    carga e (if e.pos = H.historial.length then e.borrador else linea H e.pos)

/-! ## Búsqueda -/

def coincide (q t : Texto) : Bool :=
  decide (q.length ≤ t.length) && (t.take q.length).map minuscula == q.map minuscula

/-- `std.ascii.indexOfIgnoreCase`. -/
def indice (q : Texto) : Texto → Option Nat
  | [] => if coincide q [] then some 0 else none
  | c :: t => if coincide q (c :: t) then some 0 else (indice q t).map (· + 1)

/-- El bucle de `searchBack`, desde `fin` hacia atrás. -/
def buscaAtras (H : Entorno) (b : Busqueda) : Nat → Option (Nat × Nat)
  | 0 => none
  | i + 1 =>
    match indice b.query (linea H i) with
    | none => buscaAtras H b i
    | some at' =>
      if b.hallado.any (fun m => decide (i < m.1) && linea H i == linea H m.1)
      then buscaAtras H b i else some (i, at')

def busca (H : Entorno) (b : Busqueda) (fin : Nat) : Busqueda :=
  match buscaAtras H b fin with
  | some r => { b with hallado := some r, fallida := false }
  | none => { b with fallida := true }

def acepta (H : Entorno) (e : Estado) (b : Busqueda) : Estado :=
  let e := { e with busqueda := none }
  match b.hallado with
  | none => e
  | some (m, at') => mueve (irA H e m) at'

/-! ## Las teclas: `feed` -/

def feedNormal (H : Entorno) (e : Estado) (c : Nat) : Estado :=
  if c = 9 then completa H e
  else if c = 0x1b then { e with modo := .esc }
  else if c = 0x7f ∨ c = 8 then borra e (anterior e.buf e.cursor) e.cursor
  else if c = 1 then mueve e 0
  else if c = 5 then mueve e e.buf.length
  else if c = 2 then mueve e (anterior e.buf e.cursor)
  else if c = 6 then mueve e (siguiente e.buf e.cursor)
  else if c = 0x10 then subir H e
  else if c = 0x0e then bajar H e
  else if c = 0x12 then { e with busqueda := some {} }
  else if c = 4 then borra e e.cursor (siguiente e.buf e.cursor)
  else if c = 0x0b then borra e e.cursor e.buf.length
  else if c = 0x15 then borra e 0 e.cursor
  else if c = 0x17 then borra e (palabraIzq e) e.cursor
  else if 0x20 ≤ c then teclea e c
  else e -- Enter, Ctrl-C y Ctrl-L no cambian la línea

def feedEsc (e : Estado) (c : Nat) : Estado :=
  let e := { e with modo := .normal }
  if c = 91 then { e with modo := .csi, params := [] }
  else if c = 79 then { e with modo := .ss3 }
  else if c = 98 then mueve e (palabraIzq e)
  else if c = 102 then mueve e (palabraDer e)
  else e

def feedCsi (H : Entorno) (e : Estado) (c : Nat) : Estado :=
  if 0x30 ≤ c ∧ c ≤ 0x3f then
    if e.params.length < 8 then { e with params := e.params ++ [c] } else e
  else
    let porPalabras := e.params.contains 59
    let p := e.params
    let e := { e with modo := .normal }
    if c = 65 then subir H e
    else if c = 66 then bajar H e
    else if c = 67 then mueve e (if porPalabras then palabraDer e else siguiente e.buf e.cursor)
    else if c = 68 then mueve e (if porPalabras then palabraIzq e else anterior e.buf e.cursor)
    else if c = 72 then mueve e 0
    else if c = 70 then mueve e e.buf.length
    else if c = 126 then
      if p = [49] ∨ p = [55] then mueve e 0
      else if p = [52] ∨ p = [56] then mueve e e.buf.length
      else if p = [51] then borra e e.cursor (siguiente e.buf e.cursor)
      else e
    else e

def feedSs3 (H : Entorno) (e : Estado) (c : Nat) : Estado :=
  let e := { e with modo := .normal }
  if c = 65 then subir H e
  else if c = 66 then bajar H e
  else if c = 67 then mueve e (siguiente e.buf e.cursor)
  else if c = 68 then mueve e (anterior e.buf e.cursor)
  else if c = 72 then mueve e 0
  else if c = 70 then mueve e e.buf.length
  else e

def feedBusqueda (H : Entorno) (e : Estado) (b : Busqueda) (c : Nat) : Estado :=
  if c = 0x12 then
    if b.query = [] then e
    else { e with busqueda := some (busca H b ((b.hallado.map (·.1)).getD H.historial.length)) }
  else if c = 0x7f ∨ c = 8 then
    let b : Busqueda := { query := b.query.take (anterior b.query b.query.length) }
    { e with busqueda := some (if b.query = [] then b else busca H b H.historial.length) }
  else if c = 3 ∨ c = 7 then { e with busqueda := none }
  else if 0x20 ≤ c then
    match junta e.parcial c with
    | (p, none) => { e with parcial := p }
    | (p, some ch) =>
      if 64 < b.query.length + ch.length then { e with parcial := p }
      else { e with
        parcial := p
        busqueda := some (busca H { b with query := b.query ++ ch }
          ((b.hallado.map (·.1 + 1)).getD H.historial.length)) }
  else feedNormal H (acepta H e b) c

def feed (H : Entorno) (e : Estado) (c : Nat) : Estado :=
  let e := if esCont c then e else { e with parcial := [] }
  match e.modo with
  | .normal => match e.busqueda with
    | some b => feedBusqueda H e b c
    | none => feedNormal H e c
  | .esc => feedEsc e c
  | .csi => feedCsi H e c
  | .ss3 => feedSs3 H e c

/-! ## El invariante -/

/-- Lo que se supone del entorno: el historial es UTF-8 válido y los nombres que se completan son
ASCII (el lexer no admite otros). -/
structure Correcto (H : Entorno) : Prop where
  historial : ∀ t ∈ H.historial, Valido t
  nombres : ∀ p, ∀ c ∈ H.candidatos p, ∀ x ∈ c.1, x < 0x80

structure InvBusqueda (H : Entorno) (b : Busqueda) : Prop where
  valida : Valido b.query
  cabe : b.query.length ≤ 64
  /-- La coincidencia es una línea que existe y empieza entre dos caracteres de ella. -/
  hallado : ∀ m ∈ b.hallado, m.1 < H.historial.length ∧ Frontera (linea H m.1) m.2

structure Inv (H : Entorno) (e : Estado) : Prop where
  /-- Texto válido, cursor dentro de él y entre dos caracteres. -/
  texto : Frontera e.buf e.cursor
  cabe : e.buf.length ≤ maxTexto
  pos : e.pos ≤ H.historial.length
  borrador : Valido e.borrador
  borradorCabe : e.borrador.length ≤ maxTexto
  params : e.params.length ≤ 8
  /-- Siempre queda sitio en `partial: [4]u8` para el byte que llega. -/
  parcial : e.parcial.length ≤ 3
  busqueda : ∀ b ∈ e.busqueda, InvBusqueda H b

variable {H : Entorno} {e : Estado}

theorem inicial_inv (H : Entorno) : Inv H (inicial H) :=
  ⟨frontera_cero .nil, by simp [inicial], Nat.le_refl _, .nil, by simp [inicial],
    by simp [inicial], by simp [inicial], by simp [inicial]⟩

theorem mueve_inv (h : Inv H e) {p : Nat} (hp : Frontera e.buf p) : Inv H (mueve e p) :=
  { h with texto := hp }

theorem borra_inv (h : Inv H e) {a b : Nat} (ha : Frontera e.buf a) (hb : Frontera e.buf b) :
    Inv H (borra e a b) := by
  rw [borra]; split
  · exact h
  · have hl : (e.buf.take a).length = a := by rw [List.length_take]; have := ha.1; omega
    refine { h with texto := ⟨?_, ?_, ?_⟩, cabe := ?_ }
    · simp only [List.length_append, hl]; omega
    · rw [List.take_left' hl]; exact ha.2.1
    · rw [List.drop_left' hl]; exact hb.2.2
    · have := h.cabe
      have := ha.1
      have := hb.1
      simp only [List.length_append, hl, List.length_drop]; omega

theorem inserta_inv (h : Inv H e) {t : Texto}
    (ht : Valido (t.take (maxTexto - e.buf.length))) : Inv H (inserta e t) := by
  have hc := h.texto.1
  have hl : (e.buf.take e.cursor).length = e.cursor := by rw [List.length_take]; omega
  have hl' : (e.buf.take e.cursor ++ t.take (maxTexto - e.buf.length)).length =
      e.cursor + (t.take (maxTexto - e.buf.length)).length := by rw [List.length_append, hl]
  refine { h with texto := ⟨?_, ?_, ?_⟩, cabe := ?_ }
  · simp only [inserta, List.length_append, hl]; omega
  · simp only [inserta]; rw [List.take_left' hl']; exact h.texto.2.1.append ht
  · simp only [inserta]; rw [List.drop_left' hl']; exact h.texto.2.2
  · have := h.cabe
    simp only [inserta, List.length_append, hl, List.length_drop, List.length_take]; omega

theorem inserta_ascii (h : Inv H e) {t : Texto} (ht : ∀ x ∈ t, x < 0x80) : Inv H (inserta e t) :=
  inserta_inv h (Valido.ascii (fun x hx => ht x (List.mem_of_mem_take hx)))

theorem longitud_le {a n : Nat} (h : longitud a = some n) : n ≤ 4 := by
  unfold longitud at h
  (repeat' split at h) <;> simp at h <;> omega

theorem junta_spec (p : Texto) (c : Nat) :
    (junta p c).1.length ≤ 3 ∧ ∀ ch ∈ (junta p c).2, esUtf8 ch = true := by
  simp only [junta]
  split
  · simp
  · next n hn =>
    have := longitud_le hn
    split
    · next hl => exact ⟨by dsimp only; omega, by simp⟩
    · split
      · next hu => simpa using hu
      · simp

theorem teclea_inv (h : Inv H e) (c : Nat) : Inv H (teclea e c) := by
  have hj := junta_spec e.parcial c
  rw [teclea]
  split
  · next p hp => rw [hp] at hj; exact { h with parcial := hj.1 }
  · next p ch hp =>
    rw [hp] at hj
    have h' : Inv H { e with parcial := p } := { h with parcial := hj.1 }
    split
    · exact h'
    · next hc =>
      apply inserta_inv h'
      rw [List.take_of_length_le (by simp only; omega)]
      exact .uno (hj.2 ch rfl)

theorem no_palabra {c : Nat} (h : esPalabra c = false) : c < 0x80 := by
  simp [esPalabra] at h; omega

theorem palabraIzq_frontera (h : Inv H e) : Frontera e.buf (palabraIzq e) := by
  have hv := h.texto.valido
  have hc := h.texto.1
  have h1 := retrocede_spec (fun i => !esPalabra (e.buf.getD (i - 1) 0)) e.cursor
  have h2 := retrocede_spec (fun i => esPalabra (e.buf.getD (i - 1) 0))
    (retrocede (fun i => !esPalabra (e.buf.getD (i - 1) 0)) e.cursor)
  change palabraIzq e ≤ _ ∧ (palabraIzq e = 0 ∨ esPalabra (e.buf.getD (palabraIzq e - 1) 0) = false)
    at h2
  rcases Nat.eq_zero_or_pos (palabraIzq e) with h0 | h0
  · rw [h0]; exact frontera_cero hv
  · have hw : esPalabra (e.buf.getD (palabraIzq e - 1) 0) = false := by
      rcases h2.2 with h | h
      · omega
      · exact h
    have := tras_ascii hv (palabraIzq e - 1) (by omega) (no_palabra hw)
    rwa [Nat.sub_add_cancel h0] at this

theorem palabraDer_frontera (h : Inv H e) : Frontera e.buf (palabraDer e) := by
  have hc := h.texto.1
  have h1 := avanza_spec (fun i => !esPalabra (e.buf.getD i 0)) (e.buf.length - e.cursor) e.cursor
  simp only [palabraDer]
  generalize avanza (fun i => !esPalabra (e.buf.getD i 0)) _ _ = i at *
  have h2 := avanza_spec (fun i => esPalabra (e.buf.getD i 0)) (e.buf.length - i) i
  refine corte h.texto.valido _ (by omega) (.inr ?_)
  rcases h2.2.2 with h | h
  · rw [h, getD_fin _ (by omega)]; rfl
  · have := no_palabra h
    exact decide_eq_false (by omega)

theorem completa_inv (hH : Correcto H) (h : Inv H e) : Inv H (completa H e) := by
  simp only [completa]
  split
  · exact h
  · have hn := hH.nombres
      ((e.buf.take e.cursor).drop (retrocede (fun i => esIdent (e.buf.getD (i - 1) 0)) e.cursor))
    split
    · exact h
    · next n ll heq =>
      rw [heq] at hn
      have h1 := inserta_ascii h (t := n.drop
        (e.cursor - retrocede (fun i => esIdent (e.buf.getD (i - 1) 0)) e.cursor))
        (fun x hx => hn (n, ll) (by simp) x (List.mem_of_mem_drop hx))
      split
      · exact inserta_ascii h1 (by simp)
      · exact h1
    · next n ll r _ heq =>
      rw [heq] at hn
      exact inserta_ascii h
        (fun x hx => hn (n, ll) (by simp) x (List.mem_of_mem_take (List.mem_of_mem_drop hx)))

theorem linea_valida (hH : Correcto H) (p : Nat) :
    Valido (linea H p) ∧ (linea H p).length ≤ maxTexto := by
  have hv : Valido (H.historial.getD p []) := by
    rw [List.getD_eq_getElem?_getD]
    cases hg : H.historial[p]? with
    | none => exact .nil
    | some t => exact hH.historial t (List.mem_of_getElem? hg)
  rw [linea, recorta]; split
  · next h => exact ⟨hv, h⟩
  · have hs := retrocede_spec (fun j => esCont ((H.historial.getD p []).getD j 0)) maxTexto
    exact ⟨(corte hv _ (by omega) hs.2).2.1, by rw [List.length_take]; omega⟩

theorem carga_inv (h : Inv H e) {t : Texto} (ht : Valido t) (hl : t.length ≤ maxTexto) :
    Inv H (carga e t) :=
  { h with texto := frontera_fin ht, cabe := hl }

theorem irA_inv (hH : Correcto H) (h : Inv H e) {p : Nat} (hp : p ≤ H.historial.length) :
    Inv H (irA H e p) := by
  have hl := linea_valida hH p
  refine carga_inv (e := { e with borrador := _, pos := p }) ?_ hl.1 hl.2
  refine { h with pos := hp, borrador := ?_, borradorCabe := ?_ } <;> dsimp only <;> split
  · exact h.texto.valido
  · exact h.borrador
  · exact h.cabe
  · exact h.borradorCabe

theorem subir_inv (hH : Correcto H) (h : Inv H e) : Inv H (subir H e) := by
  rw [subir]; split
  · exact h
  · exact irA_inv hH h (by have := h.pos; omega)

theorem bajar_inv (hH : Correcto H) (h : Inv H e) : Inv H (bajar H e) := by
  rw [bajar]; split
  · exact h
  · have h' : Inv H { e with pos := e.pos + 1 } := { h with pos := by dsimp only; omega }
    have hl := linea_valida hH (e.pos + 1)
    dsimp only
    split
    · exact carga_inv h' h.borrador h.borradorCabe
    · exact carga_inv h' hl.1 hl.2

/-! ### Búsqueda -/

theorem minuscula_cont (c : Nat) : esCont (minuscula c) = esCont c := by
  unfold minuscula; split
  · simp only [esCont, decide_eq_decide]; omega
  · rfl

theorem indice_spec {q : Texto} : ∀ {t : Texto} {k : Nat}, indice q t = some k →
    k ≤ t.length ∧ coincide q (t.drop k) = true
  | [], k, h => by
    simp only [indice] at h
    split at h <;> simp at h
    next hc => subst h; exact ⟨Nat.le_refl _, hc⟩
  | c :: t, k, h => by
    simp only [indice] at h
    split at h
    · next hc => simp at h; subst h; exact ⟨Nat.zero_le _, hc⟩
    · obtain ⟨j, hj, rfl⟩ := Option.map_eq_some_iff.mp h
      have ih := indice_spec hj
      exact ⟨by simp; exact ih.1, by simpa using ih.2⟩

/-- Lo buscado empieza por un carácter entero, así que donde aparece también. -/
theorem indice_frontera {q t : Texto} {k : Nat} (hq : Valido q) (h0 : q ≠ []) (ht : Valido t)
    (h : indice q t = some k) : Frontera t k := by
  obtain ⟨hk, hc⟩ := indice_spec h
  refine corte ht k hk (.inr ?_)
  cases hq with
  | nil => exact absurd rfl h0
  | @cons c s hu _ =>
    obtain ⟨a, r, rfl, ha, _⟩ := forma hu
    rw [coincide, Bool.and_eq_true] at hc
    obtain ⟨hl, hm⟩ := hc
    cases hd : t.drop k with
    | nil => rw [hd] at hl; simp at hl
    | cons x y =>
      rw [hd] at hm
      simp at hm
      have hx : t.getD k 0 = x := by
        have : (t.drop k)[0]? = some x := by rw [hd]; rfl
        rw [List.getElem?_drop, Nat.add_zero] at this
        rw [List.getD_eq_getElem?_getD, this]; rfl
      rw [hx, ← minuscula_cont, hm.1, minuscula_cont, ha]

theorem buscaAtras_spec (hH : Correcto H) {b : Busqueda} (hq : Valido b.query)
    (h0 : b.query ≠ []) : ∀ fin ≤ H.historial.length, ∀ m ∈ buscaAtras H b fin,
      m.1 < H.historial.length ∧ Frontera (linea H m.1) m.2
  | 0, _, m, h => by simp [buscaAtras] at h
  | i + 1, hi, m, h => by
    have ih := buscaAtras_spec hH hq h0 i (by omega) m
    simp only [buscaAtras] at h
    split at h
    · exact ih h
    · next k hk =>
      split at h
      · exact ih h
      · simp at h; subst h
        exact ⟨by dsimp only; omega, indice_frontera hq h0 (linea_valida hH i).1 hk⟩

theorem busca_inv (hH : Correcto H) {b : Busqueda} (h : InvBusqueda H b) (h0 : b.query ≠ [])
    {fin : Nat} (hf : fin ≤ H.historial.length) : InvBusqueda H (busca H b fin) := by
  rw [busca]; split
  · next r hr =>
    refine { h with hallado := fun m hm => ?_ }
    simp at hm; subst hm
    exact buscaAtras_spec hH h.valida h0 fin hf r hr
  · exact { h with }

theorem acepta_inv (hH : Correcto H) (h : Inv H e) {b : Busqueda} (hb : InvBusqueda H b) :
    Inv H (acepta H e b) := by
  have h' : Inv H { e with busqueda := none } := { h with busqueda := by simp }
  simp only [acepta]; split
  · exact h'
  · next m k hm =>
    have := hb.hallado (m, k) hm
    exact mueve_inv (irA_inv hH h' (Nat.le_of_lt this.1)) this.2

/-! ### Teclas -/

theorem si_inv {p : Prop} [Decidable p] {a b : Estado} (ha : Inv H a) (hb : Inv H b) :
    Inv H (if p then a else b) := by split <;> assumption

theorem feedNormal_inv (hH : Correcto H) (h : Inv H e) (c : Nat) : Inv H (feedNormal H e c) := by
  have hv := h.texto.valido
  have ha := (anterior_frontera hv h.texto.1).1
  have hs := (siguiente_frontera hv h.texto.1).1
  unfold feedNormal
  refine si_inv (completa_inv hH h) ?_
  refine si_inv { h with } ?_
  refine si_inv (borra_inv h ha h.texto) ?_
  refine si_inv (mueve_inv h (frontera_cero hv)) ?_
  refine si_inv (mueve_inv h (frontera_fin hv)) ?_
  refine si_inv (mueve_inv h ha) ?_
  refine si_inv (mueve_inv h hs) ?_
  refine si_inv (subir_inv hH h) ?_
  refine si_inv (bajar_inv hH h) ?_
  refine si_inv { h with busqueda := fun b hb => ?_ } ?_
  · simp at hb; subst hb
    exact ⟨.nil, by simp, by simp⟩
  refine si_inv (borra_inv h h.texto hs) ?_
  refine si_inv (borra_inv h h.texto (frontera_fin hv)) ?_
  refine si_inv (borra_inv h (frontera_cero hv) h.texto) ?_
  refine si_inv (borra_inv h (palabraIzq_frontera h) h.texto) ?_
  exact si_inv (teclea_inv h c) h

theorem normal_inv (h : Inv H e) : Inv H { e with modo := .normal } := { h with }

theorem feedEsc_inv (h : Inv H e) (c : Nat) : Inv H (feedEsc e c) := by
  have h' := normal_inv h
  unfold feedEsc
  dsimp only
  split; · exact { h' with params := by simp }
  split; · exact { h' with }
  split; · exact mueve_inv h' (palabraIzq_frontera h')
  split; · exact mueve_inv h' (palabraDer_frontera h')
  exact h'

theorem feedCsi_inv (hH : Correcto H) (h : Inv H e) (c : Nat) : Inv H (feedCsi H e c) := by
  have h' := normal_inv h
  have hv := h.texto.valido
  have ha := (anterior_frontera hv h.texto.1).1
  have hs := (siguiente_frontera hv h.texto.1).1
  unfold feedCsi
  split
  · split
    · exact { h with params := by simp; omega }
    · exact h
  dsimp only
  split; · exact subir_inv hH h'
  split; · exact bajar_inv hH h'
  split
  · refine mueve_inv h' ?_
    split
    · exact palabraDer_frontera h'
    · exact hs
  split
  · refine mueve_inv h' ?_
    split
    · exact palabraIzq_frontera h'
    · exact ha
  split; · exact mueve_inv h' (frontera_cero hv)
  split; · exact mueve_inv h' (frontera_fin hv)
  split
  · split; · exact mueve_inv h' (frontera_cero hv)
    split; · exact mueve_inv h' (frontera_fin hv)
    split; · exact borra_inv h' h.texto hs
    exact h'
  exact h'

theorem feedSs3_inv (hH : Correcto H) (h : Inv H e) (c : Nat) : Inv H (feedSs3 H e c) := by
  have h' := normal_inv h
  have hv := h.texto.valido
  unfold feedSs3
  dsimp only
  split; · exact subir_inv hH h'
  split; · exact bajar_inv hH h'
  split; · exact mueve_inv h' (siguiente_frontera hv h.texto.1).1
  split; · exact mueve_inv h' (anterior_frontera hv h.texto.1).1
  split; · exact mueve_inv h' (frontera_cero hv)
  split; · exact mueve_inv h' (frontera_fin hv)
  exact h'

theorem feedBusqueda_inv (hH : Correcto H) (h : Inv H e) {b : Busqueda} (hb : InvBusqueda H b)
    (c : Nat) : Inv H (feedBusqueda H e b c) := by
  have pon : ∀ {e' : Estado} {b' : Busqueda}, Inv H e' → InvBusqueda H b' →
      Inv H { e' with busqueda := some b' } := fun he hb' =>
    { he with busqueda := fun x hx => by simp at hx; subst hx; exact hb' }
  unfold feedBusqueda
  split
  · split
    · exact h
    · next h0 =>
      refine pon h (busca_inv hH hb h0 ?_)
      cases hm : b.hallado with
      | none => simp
      | some m => simpa using Nat.le_of_lt (hb.hallado m hm).1
  split
  · have ha := (anterior_frontera hb.valida (Nat.le_refl _)).1
    have hb' : InvBusqueda H { query := b.query.take (anterior b.query b.query.length) } :=
      ⟨ha.2.1, by have := hb.cabe; simp only [List.length_take]; omega, by simp⟩
    refine pon h ?_
    dsimp only
    split
    · exact hb'
    · next h0 => exact busca_inv hH hb' h0 (Nat.le_refl _)
  split
  · exact { h with busqueda := by simp }
  split
  · have hj := junta_spec e.parcial c
    split
    · next p hp => rw [hp] at hj; exact { h with parcial := hj.1 }
    · next p ch hp =>
      rw [hp] at hj
      have h' : Inv H { e with parcial := p } := { h with parcial := hj.1 }
      have hu := hj.2 ch rfl
      split
      · exact h'
      · refine pon h' (busca_inv hH ?_ ?_ ?_)
        · exact { hb with
            valida := hb.valida.append (.uno hu)
            cabe := by simp only [List.length_append]; omega }
        · obtain ⟨a, t, rfl, _⟩ := forma hu
          simp
        · cases hm : b.hallado with
          | none => simp
          | some m => exact (hb.hallado m hm).1
  exact feedNormal_inv hH (acepta_inv hH h hb) c

/-- Ninguna tecla rompe el invariante: el byte puede ser cualquiera. -/
theorem feed_inv (hH : Correcto H) (h : Inv H e) (c : Nat) : Inv H (feed H e c) := by
  have h' : Inv H (if esCont c then e else { e with parcial := [] }) := by
    split
    · exact h
    · exact { h with parcial := by simp }
  simp only [feed]
  generalize (if esCont c then e else { e with parcial := [] }) = e' at *
  split
  · split
    · next b hb => exact feedBusqueda_inv hH h' (h'.busqueda b hb) c
    · exact feedNormal_inv hH h' c
  · exact feedEsc_inv h' c
  · exact feedCsi_inv hH h' c
  · exact feedSs3_inv hH h' c

/-- Tras cualquier secuencia de bytes desde la línea vacía, el texto es UTF-8 válido, cabe en el
búfer y el cursor está dentro, entre dos caracteres. -/
theorem siempre_valido (hH : Correcto H) (teclas : List Nat) :
    let e := teclas.foldl (feed H) (inicial H)
    Valido e.buf ∧ e.buf.length ≤ maxTexto ∧ Frontera e.buf e.cursor := by
  have : ∀ (ts : List Nat) (e : Estado), Inv H e → Inv H (ts.foldl (feed H) e) := by
    intro ts
    induction ts with
    | nil => intro e h; exact h
    | cons c ts ih => intro e h; exact ih _ (feed_inv hH h c)
  have h := this teclas _ (inicial_inv H)
  exact ⟨h.texto.valido, h.cabe, h.texto⟩

/-! ## Teclear sí escribe -/

theorem feed_imprimible {c : Nat} (hm : e.modo = .normal) (hb : e.busqueda = none)
    (h : 0x20 ≤ c) (h' : c ≠ 0x7f) :
    feed H e c = teclea (if esCont c then e else { e with parcial := [] }) c := by
  have : ∀ e' : Estado, feedNormal H e' c = teclea e' c := by
    intro e'
    unfold feedNormal
    repeat rw [ite_eq_right (by omega)]
    rw [ite_eq_left h]
  by_cases hc : esCont c <;> simp [feed, hc, hm, hb, this]

/-- Al teclear los bytes de un carácter imprimible se inserta entero si cabe y, si no, el texto y
el cursor se quedan como estaban. -/
theorem teclear_caracter {ch : Texto} (hu : esUtf8 ch = true) (himp : ∀ x ∈ ch, 0x20 ≤ x ∧ x ≠ 0x7f)
    (hm : e.modo = .normal) (hb : e.busqueda = none) :
    ch.foldl (feed H) e =
      if maxTexto < e.buf.length + ch.length then { e with parcial := [] }
      else { e with
        parcial := []
        buf := e.buf.take e.cursor ++ ch ++ e.buf.drop e.cursor
        cursor := e.cursor + ch.length } := by
  have hu' := hu
  obtain ⟨a, t, rfl, ha, ht, _, hl⟩ := forma hu
  have final : ∀ (p : Texto) (c : Nat), p ++ [c] = a :: t →
      teclea { e with parcial := p } c =
        if maxTexto < e.buf.length + (a :: t).length then { e with parcial := [] }
        else { e with
          parcial := []
          buf := e.buf.take e.cursor ++ (a :: t) ++ e.buf.drop e.cursor
          cursor := e.cursor + (a :: t).length } := by
    intro p c hp
    have hj : junta p c = ([], some (a :: t)) := by
      simp only [junta, hp, List.headD_cons, hl, Nat.lt_irrefl, ite_false, hu', ite_true]
    simp only [teclea, hj]
    split
    · rfl
    · simp only [inserta]
      rw [List.take_of_length_le (l := a :: t) (by omega)]
  have medio : ∀ (p : Texto) (c : Nat) (r : Texto), p ++ c :: r = a :: t → r ≠ [] →
      teclea { e with parcial := p } c = { e with parcial := p ++ [c] } := by
    intro p c r hp hr
    have h1 : (p ++ [c]).headD 0 = a := by cases p <;> simp_all
    have h2 : (p ++ [c]).length < (a :: t).length := by
      rw [← hp]; simp; exact List.length_pos_iff.mpr hr
    simp only [teclea, junta, h1, hl, h2, ite_true]
  have pasos : ∀ (r p : Texto) (c : Nat), p ++ c :: r = a :: t → (∀ x ∈ r, esCont x = true) →
      (∀ x ∈ r, 0x20 ≤ x ∧ x ≠ 0x7f) →
      r.foldl (feed H) (teclea { e with parcial := p } c) =
        if maxTexto < e.buf.length + (a :: t).length then { e with parcial := [] }
        else { e with
          parcial := []
          buf := e.buf.take e.cursor ++ (a :: t) ++ e.buf.drop e.cursor
          cursor := e.cursor + (a :: t).length } := by
    intro r
    induction r with
    | nil => intro p c hp _ _; exact final p c hp
    | cons x r ih =>
      intro p c hp hr hi
      rw [medio p c (x :: r) hp (by simp), List.foldl_cons,
        feed_imprimible (e := { e with parcial := p ++ [c] }) hm hb
          (hi x (by simp)).1 (hi x (by simp)).2, hr x (by simp)]
      exact ih (p ++ [c]) x (by simpa using hp)
        (fun y hy => hr y (List.mem_cons_of_mem _ hy))
        (fun y hy => hi y (List.mem_cons_of_mem _ hy))
  rw [List.foldl_cons, feed_imprimible hm hb (himp a (by simp)).1 (himp a (by simp)).2, ha]
  exact pasos t [] a rfl ht (fun x hx => himp x (List.mem_cons_of_mem _ hx))

end Editor
