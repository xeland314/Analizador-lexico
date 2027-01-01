/-!
# Recortes del texto capturado

Modelo de `src/core/text.c` y de las capturas de `src/language/lexer.l`. El `for` y las llamadas
a `sum`, `plot`… se guardan como texto, se cortan en partes y cada parte se vuelve a analizar.
Aquí se demuestra que los cortes caen donde deben y que no cambian lo que se lee.
-/
namespace Texto

abbrev Cadena := List Char

/-! ## Piezas

Tanto el lexer como `text.c` avanzan pieza a pieza (`skip_quoted`): un comentario o un literal
entre comillas cerrado en su línea es una sola, y lo demás va carácter a carácter. -/

inductive Trozo
  | suelto (c : Char)
  /-- `q` es `#` o `"`. -/
  | cita (q : Char) (dentro : Cadena)
deriving DecidableEq

def Trozo.texto : Trozo → Cadena
  | .suelto c => [c]
  | .cita q d => q :: (d ++ [q])

def texto : List Trozo → Cadena
  | [] => []
  | t :: r => t.texto ++ texto r

def esComilla (c : Char) : Bool := c == '#' || c == '"'

/-- Lo que hay hasta el cierre `q`, en la misma línea, y lo que sigue. -/
def cerrada (q : Char) : Cadena → Option (Cadena × Cadena)
  | [] => none
  | c :: r =>
    if c = '\n' then none
    else if c = q then some ([], r)
    else (cerrada q r).map fun p => (c :: p.1, p.2)

def limpia (q : Char) (d : Cadena) : Prop := ∀ c ∈ d, c ≠ '\n' ∧ c ≠ q

theorem cerrada_spec {q : Char} : ∀ {s d r : Cadena}, cerrada q s = some (d, r) →
    s = d ++ q :: r ∧ limpia q d
  | [], _, _, h => by simp [cerrada] at h
  | c :: s, d, r, h => by
    rw [cerrada] at h
    split at h
    · simp at h
    · next hn =>
      split at h
      · next hq => simp at h; obtain ⟨rfl, rfl⟩ := h; simp [hq, limpia]
      · next hq =>
        obtain ⟨⟨d', r'⟩, h', e⟩ := Option.map_eq_some_iff.mp h
        simp at e; obtain ⟨rfl, rfl⟩ := e
        obtain ⟨rfl, hl⟩ := cerrada_spec h'
        refine ⟨rfl, fun x hx => ?_⟩
        rcases List.mem_cons.mp hx with rfl | hx
        · exact ⟨hn, hq⟩
        · exact hl x hx

theorem cerrada_limpia {q : Char} (hq : q ≠ '\n') : ∀ {d : Cadena} (r : Cadena), limpia q d →
    cerrada q (d ++ q :: r) = some (d, r)
  | [], r, _ => by simp [cerrada, hq]
  | c :: d, r, h => by
    have hc := h c (by simp)
    have ih := cerrada_limpia hq r (d := d) fun x hx => h x (List.mem_cons_of_mem _ hx)
    simp [cerrada, hc.1, hc.2, ih]

/-- Una comilla sin cerrar en un texto tampoco se cierra en un trozo inicial suyo. -/
theorem abierta_prefijo {q : Char} : ∀ {x y : Cadena}, cerrada q (x ++ y) = none →
    cerrada q x = none
  | [], _, _ => rfl
  | c :: x, y, h => by
    simp only [List.cons_append, cerrada] at h ⊢
    split
    · rfl
    · next hn =>
      rw [ite_eq_right hn] at h
      split
      · next hq => rw [ite_eq_left hq] at h; simp at h
      · next hq =>
        rw [ite_eq_right hq] at h
        simp at h ⊢
        exact abierta_prefijo h

/-- Ni al añadirle otras líneas detrás. -/
theorem abierta_linea {q : Char} : ∀ {x : Cadena} (y : Cadena), cerrada q x = none →
    cerrada q (x ++ '\n' :: y) = none
  | [], _, _ => by simp [cerrada]
  | c :: x, y, h => by
    simp only [List.cons_append, cerrada] at h ⊢
    split
    · rfl
    · next hn =>
      rw [ite_eq_right hn] at h
      split
      · next hq => rw [ite_eq_left hq] at h; simp at h
      · next hq =>
        rw [ite_eq_right hq] at h
        simp at h ⊢
        exact abierta_linea y h

def trozos (s : Cadena) : List Trozo :=
  match s with
  | [] => []
  | c :: r =>
    if esComilla c then
      match h : cerrada c r with
      | some (d, r') => .cita c d :: trozos r'
      | none => .suelto c :: trozos r
    else .suelto c :: trozos r
termination_by s.length
decreasing_by
  · have := (cerrada_spec h).1; subst this; simp; omega
  · simp
  · simp

theorem trozos_suelto {c : Char} {r : Cadena} (h : esComilla c = true → cerrada c r = none) :
    trozos (c :: r) = .suelto c :: trozos r := by
  rw [trozos]
  split
  · next hc =>
    split
    · next hs => rw [h hc] at hs; simp at hs
    · rfl
  · rfl

theorem trozos_cita {q : Char} {d r : Cadena} (hq : esComilla q = true) (hd : limpia q d) :
    trozos (q :: (d ++ q :: r)) = .cita q d :: trozos r := by
  have hn : q ≠ '\n' := by rintro rfl; simp [esComilla] at hq
  have hc := cerrada_limpia hn r hd
  rw [trozos, ite_eq_left hq]
  split
  · next hs => rw [hc] at hs; simp at hs; simp [hs]
  · next hs => rw [hc] at hs; simp at hs

/-- No se pierde ni se añade nada. -/
theorem texto_trozos (s : Cadena) : texto (trozos s) = s := by
  induction s using trozos.induct with
  | case1 => simp [trozos, texto]
  | case2 c r hc d r' h ih =>
    obtain ⟨rfl, hd⟩ := cerrada_spec h
    rw [trozos_cita hc hd]; simp [texto, Trozo.texto, ih]
  | case3 c r hc h ih =>
    rw [trozos_suelto (fun _ => h)]; simp [texto, Trozo.texto, ih]
  | case4 c r hc ih =>
    rw [trozos_suelto (fun h => absurd h hc)]; simp [texto, Trozo.texto, ih]

/-- Las piezas son las que se leerían en su texto. -/
def Bien (ts : List Trozo) : Prop := trozos (texto ts) = ts

theorem trozos_bien (s : Cadena) : Bien (trozos s) := by rw [Bien, texto_trozos]

theorem texto_append (a b : List Trozo) : texto (a ++ b) = texto a ++ texto b := by
  induction a with
  | nil => rfl
  | cons t a ih => simp [texto, ih]

/-- Cuándo la pieza `t` se lee como tal delante del texto `x`. -/
def Cabe (t : Trozo) (x : Cadena) : Prop :=
  match t with
  | .suelto c => esComilla c = true → cerrada c x = none
  | .cita q d => esComilla q = true ∧ limpia q d

theorem bien_cons {t : Trozo} {ts : List Trozo} :
    Bien (t :: ts) ↔ Cabe t (texto ts) ∧ Bien ts := by
  constructor
  · intro h
    cases t with
    | suelto c =>
      simp only [Bien, texto, Trozo.texto, List.cons_append, List.nil_append] at h
      by_cases hc : esComilla c = true
      · cases hs : cerrada c (texto ts) with
        | none => rw [trozos_suelto (fun _ => hs)] at h; exact ⟨fun _ => hs, by unfold Bien; simpa using h⟩
        | some p =>
          obtain ⟨e, hd⟩ := cerrada_spec (d := p.1) (r := p.2) hs
          rw [e, trozos_cita hc hd] at h; simp at h
      · rw [trozos_suelto (fun h => absurd h hc)] at h
        exact ⟨fun h => absurd h hc, by unfold Bien; simpa using h⟩
    | cita q d =>
      simp only [Bien, texto, Trozo.texto, List.cons_append, List.append_assoc,
        List.nil_append] at h
      by_cases hc : esComilla q = true
      · cases hs : cerrada q (d ++ q :: texto ts) with
        | none => rw [trozos_suelto (fun _ => hs)] at h; simp at h
        | some p =>
          obtain ⟨e, hd⟩ := cerrada_spec (d := p.1) (r := p.2) hs
          rw [e, trozos_cita hc hd] at h
          simp at h
          have h1 := h.1
          rw [h1] at e hd
          have : texto ts = p.2 := by simpa using e
          exact ⟨⟨hc, hd⟩, by rw [Bien, this]; exact h.2⟩
      · rw [trozos_suelto (fun h => absurd h hc)] at h; simp at h
  · rintro ⟨hc, h⟩
    cases t with
    | suelto c =>
      simp only [Bien, texto, Trozo.texto, List.cons_append, List.nil_append]
      rw [trozos_suelto hc, h]
    | cita q d =>
      simp only [Bien, texto, Trozo.texto, List.cons_append, List.append_assoc, List.nil_append]
      rw [trozos_cita hc.1 hc.2, h]

/-- **Cortar entre dos piezas no cambia lo que se lee**: cada parte, analizada por separado, da
las mismas piezas que tenía dentro del texto entero. -/
theorem corte : ∀ {a b : List Trozo}, Bien (a ++ b) → Bien a ∧ Bien b
  | [], _, h => ⟨by simp [Bien, texto, trozos], h⟩
  | t :: a, b, h => by
    obtain ⟨hc, h⟩ := bien_cons.mp h
    obtain ⟨ha, hb⟩ := corte h
    refine ⟨bien_cons.mpr ⟨?_, ha⟩, hb⟩
    cases t with
    | suelto c =>
      intro hq
      have : cerrada c (texto (a ++ b)) = none := hc hq
      rw [texto_append] at this; exact abierta_prefijo this
    | cita q d => exact hc

/-- Leer línea a línea da lo mismo que leerlo todo: así cuenta las llaves el lexer cuando una
función ocupa varias líneas. -/
theorem por_lineas (x y : Cadena) :
    trozos (x ++ '\n' :: y) = trozos x ++ .suelto '\n' :: trozos y := by
  have h : ∀ a : List Trozo, Bien a → Bien (a ++ .suelto '\n' :: trozos y) := by
    intro a
    induction a with
    | nil =>
      intro _
      exact bien_cons.mpr ⟨fun h => by simp [esComilla] at h, trozos_bien y⟩
    | cons t a ih =>
      intro h
      obtain ⟨hc, ha⟩ := bien_cons.mp h
      refine bien_cons.mpr ⟨?_, ih ha⟩
      cases t with
      | suelto c =>
        intro hq
        show cerrada c (texto (a ++ .suelto '\n' :: trozos y)) = none
        rw [texto_append]
        exact abierta_linea _ (hc hq)
      | cita q d => exact hc
  have := h _ (trozos_bien x)
  rw [Bien, texto_append] at this
  simpa [texto, Trozo.texto, texto_trozos] using this

/-! ## `text_brace_balance` -/

def llaves : List Trozo → Int
  | [] => 0
  | t :: r => (if t = .suelto '{' then 1 else if t = .suelto '}' then -1 else 0) + llaves r

theorem llaves_append (a b : List Trozo) : llaves (a ++ b) = llaves a + llaves b := by
  induction a with
  | nil => simp [llaves]
  | cons t a ih => simp [llaves, ih]; omega

/-- La cuenta que lleva `CAPTURA_FUNCION` línea a línea es la del texto entero. -/
theorem llaves_por_lineas (x y : Cadena) :
    llaves (trozos (x ++ '\n' :: y)) = llaves (trozos x) + llaves (trozos y) := by
  rw [por_lineas, llaves_append]; simp [llaves]

/-! ## `text_find` -/

/-- Cuánto cambia la profundidad una pieza. -/
def salto : Trozo → Int
  | .suelto c => if c = '(' ∨ c = '[' ∨ c = '{' then 1
    else if c = ')' ∨ c = ']' ∨ c = '}' then -1 else 0
  | .cita .. => 0

def hondura : List Trozo → Int
  | [] => 0
  | t :: r => salto t + hondura r

/-- Lo que hay antes y después del primer `sep` a profundidad 0, empezando en la `d`. -/
def busca (sep : Char) (d : Int) : List Trozo → Option (List Trozo × List Trozo)
  | [] => none
  | t :: r =>
    if t = .suelto sep ∧ d = 0 then some ([], r)
    else (busca sep (d + salto t) r).map fun p => (t :: p.1, p.2)

/-- Cuántos `sep` hay a profundidad 0; para `,`, `argument.commas` del lexer. -/
def cuenta (sep : Char) (d : Int) : List Trozo → Nat
  | [] => 0
  | t :: r => (if t = .suelto sep ∧ d = 0 then 1 else 0) + cuenta sep (d + salto t) r

/-- `text_find` corta en un separador que está a profundidad 0, y es el primero. -/
theorem busca_spec {sep : Char} : ∀ {ts : List Trozo} {d : Int} {a b : List Trozo},
    busca sep d ts = some (a, b) →
      ts = a ++ .suelto sep :: b ∧ d + hondura a = 0 ∧ cuenta sep d a = 0
  | [], _, _, _, h => by simp [busca] at h
  | t :: r, d, a, b, h => by
    rw [busca] at h
    split at h
    · next hs => simp at h; obtain ⟨rfl, rfl⟩ := h; simp [hs.1, hs.2, hondura, cuenta]
    · next hs =>
      obtain ⟨⟨a', b'⟩, h', e⟩ := Option.map_eq_some_iff.mp h
      simp at e; obtain ⟨rfl, rfl⟩ := e
      obtain ⟨rfl, h1, h2⟩ := busca_spec h'
      exact ⟨rfl, by simp only [hondura]; omega, by simp only [cuenta, hs, ite_false, h2]⟩

theorem busca_cuenta {sep : Char} (hsep : salto (.suelto sep) = 0) :
    ∀ {ts : List Trozo} {d : Int},
      match busca sep d ts with
      | none => cuenta sep d ts = 0
      | some (_, b) => cuenta sep d ts = 1 + cuenta sep 0 b
  | [], _ => by simp [busca, cuenta]
  | t :: r, d => by
    have ih := busca_cuenta hsep (ts := r) (d := d + salto t)
    by_cases hs : t = .suelto sep ∧ d = 0
    · obtain ⟨rfl, rfl⟩ := hs
      simp [busca, cuenta, hsep]
    · simp only [busca, hs, ite_false, cuenta]
      cases h : busca sep (d + salto t) r with
      | none => rw [h] at ih; simpa using ih
      | some p => rw [h] at ih; simpa using ih

/-- `sum(i, a, b, expr)`: si el lexer contó tres comas o más, `sum_expression` las encuentra, y
las cuatro partes se leen igual que en la llamada. -/
theorem partes_de_sum {ts : List Trozo} (hb : Bien ts) (h : 3 ≤ cuenta ',' 0 ts) :
    ∃ i a b e r1 r2, busca ',' 0 ts = some (i, r1) ∧ busca ',' 0 r1 = some (a, r2) ∧
      busca ',' 0 r2 = some (b, e) ∧ Bien i ∧ Bien a ∧ Bien b ∧ Bien e := by
  have paso : ∀ {ts : List Trozo}, Bien ts → 1 ≤ cuenta ',' 0 ts →
      ∃ x r, busca ',' 0 ts = some (x, r) ∧ Bien x ∧ Bien r ∧
        cuenta ',' 0 ts = 1 + cuenta ',' 0 r := by
    intro ts hb h
    have hc := busca_cuenta (sep := ',') (by decide) (ts := ts) (d := 0)
    cases hs : busca ',' 0 ts with
    | none => rw [hs] at hc; simp at hc; omega
    | some p =>
      rw [hs] at hc
      have e := (busca_spec (a := p.1) (b := p.2) hs).1
      rw [e] at hb
      exact ⟨p.1, p.2, rfl, (corte hb).1, (bien_cons.mp (corte hb).2).2, hc⟩
  obtain ⟨i, r1, e1, b1, hb1, c1⟩ := paso hb (by omega)
  obtain ⟨a, r2, e2, b2, hb2, c2⟩ := paso hb1 (by omega)
  obtain ⟨b, e, e3, b3, hb3, _⟩ := paso hb2 (by omega)
  exact ⟨i, a, b, e, r1, r2, e1, e2, e3, b1, b2, b3, hb3⟩

/-! ## Espacios: `text_skip_blank` y `trim` -/

def esEspacio (c : Char) : Bool :=
  c == ' ' || c == '\t' || c == '\n' || c == '\r' || c.toNat == 11 || c.toNat == 12

/-- Los comentarios cuentan como espacios. -/
def blanco : Trozo → Bool
  | .suelto c => esEspacio c
  | .cita q _ => q == '#'

def saltaBlancos (ts : List Trozo) : List Trozo := ts.dropWhile blanco

/-- El bucle de `trim`: se queda hasta la última pieza que no es un espacio. -/
def sinCola : List Trozo → List Trozo
  | [] => []
  | t :: r => match sinCola r with
    | [] => if blanco t then [] else [t]
    | s => t :: s

def recorta (ts : List Trozo) : List Trozo := sinCola (saltaBlancos ts)

theorem sinCola_spec : ∀ ts : List Trozo,
    ∃ b, ts = sinCola ts ++ b ∧ (∀ t ∈ b, blanco t = true) ∧
      ∀ t ∈ (sinCola ts).getLast?, blanco t = false
  | [] => ⟨[], by simp [sinCola]⟩
  | t :: r => by
    obtain ⟨b, e, hb, hl⟩ := sinCola_spec r
    cases hs : sinCola r with
    | nil =>
      rw [hs] at e
      by_cases ht : blanco t = true
      · refine ⟨t :: r, by simp [sinCola, hs, ht], ?_, by simp [sinCola, hs, ht]⟩
        intro x hx
        rcases List.mem_cons.mp hx with rfl | hx
        · exact ht
        · rw [e] at hx; exact hb x hx
      · exact ⟨r, by simp [sinCola, hs, ht], by rw [e]; exact hb, by simp [sinCola, hs, ht]⟩
    | cons x s =>
      rw [hs] at e hl
      refine ⟨b, ?_, hb, ?_⟩
      · simp only [sinCola, hs]; rw [List.cons_append, ← e]
      · simp only [sinCola, hs]; rw [List.getLast?_cons_cons]; exact hl

/-- `text_slice` solo quita espacios y comentarios de los lados, y los quita todos. -/
theorem recorta_spec (ts : List Trozo) :
    ∃ a b, ts = a ++ recorta ts ++ b ∧ (∀ t ∈ a, blanco t = true) ∧ (∀ t ∈ b, blanco t = true) ∧
      (∀ t ∈ (recorta ts).head?, blanco t = false) ∧
      (∀ t ∈ (recorta ts).getLast?, blanco t = false) := by
  obtain ⟨b, e, hb, hl⟩ := sinCola_spec (saltaBlancos ts)
  refine ⟨ts.takeWhile blanco, b, ?_, ?_, hb, ?_, hl⟩
  · rw [List.append_assoc, recorta, ← e, saltaBlancos, List.takeWhile_append_dropWhile]
  · intro t ht
    have := List.all_takeWhile (p := blanco) (l := ts)
    exact List.all_eq_true.mp this t ht
  · intro t ht
    have h1 : (saltaBlancos ts).head? = some t := by
      rw [e]
      cases h : sinCola (saltaBlancos ts) with
      | nil => rw [recorta, h] at ht; simp at ht
      | cons x r => rw [recorta, h] at ht; simpa using ht
    have := List.head?_dropWhile_not blanco ts
    rw [saltaBlancos] at h1
    rw [h1] at this
    simpa using this

/-- El recorte se lee igual que dentro del texto. -/
theorem recorta_bien {ts : List Trozo} (h : Bien ts) : Bien (recorta ts) := by
  obtain ⟨a, b, e, _⟩ := recorta_spec ts
  rw [e] at h
  exact (corte (corte h).1).2

/-- `text_is_blank`. -/
theorem recorta_vacio {ts : List Trozo} : recorta ts = [] ↔ ∀ t ∈ ts, blanco t = true := by
  obtain ⟨a, b, e, ha, hb, hh, _⟩ := recorta_spec ts
  constructor
  · intro h t ht
    rw [h] at e
    rw [e] at ht
    simp at ht
    exact ht.elim (ha t) (hb t)
  · intro h
    cases hr : recorta ts with
    | nil => rfl
    | cons t r =>
      have h1 := hh t (by simp [hr])
      have h2 := h t (by rw [e, hr]; simp)
      rw [h1] at h2; simp at h2

/-! ## La captura del `for` -/

/-- `LOOP_HEADER` con los paréntesis abiertos, `LOOP_BEFORE_BODY` y `LOOP_BODY` con las llaves. -/
inductive Etapa
  | cabecera (parens : Nat)
  | antes
  | cuerpo (llaves : Nat)

/-- Las reglas de `CAPTURA_FOR`: lo capturado y lo que queda en la entrada. `none` es un mensaje
de error (falta el cuerpo o se acaba la entrada). -/
def captura : Etapa → List Trozo → Option (List Trozo × List Trozo)
  | _, [] => none
  | .cabecera n, t :: r =>
    let e := if t = .suelto '(' then .cabecera (n + 1)
      else if t = .suelto ')' then (if n = 1 then .antes else .cabecera (n - 1))
      else .cabecera n
    (captura e r).map fun p => (t :: p.1, p.2)
  | .antes, t :: r =>
    if blanco t then (captura .antes r).map fun p => (t :: p.1, p.2)
    else if t = .suelto '{' then (captura (.cuerpo 1) r).map fun p => (t :: p.1, p.2)
    else none
  | .cuerpo n, t :: r =>
    if t = .suelto '}' ∧ n = 1 then some ([t], r)
    else
      let e := if t = .suelto '{' then .cuerpo (n + 1)
        else if t = .suelto '}' then .cuerpo (n - 1) else .cuerpo n
      (captura e r).map fun p => (t :: p.1, p.2)

/-- `text_matching_paren`, con `n` paréntesis ya abiertos: lo anterior al cierre y lo que sigue. -/
def cierre (n : Nat) : List Trozo → Option (List Trozo × List Trozo)
  | [] => none
  | t :: r =>
    if t = .suelto ')' ∧ n = 1 then some ([], r)
    else
      let n := if t = .suelto '(' then n + 1 else if t = .suelto ')' then n - 1 else n
      (cierre n r).map fun p => (t :: p.1, p.2)

theorem captura_cuerpo : ∀ {ts : List Trozo} {n : Nat} {cap resto : List Trozo},
    captura (.cuerpo n) ts = some (cap, resto) →
      ∃ c, cap = c ++ [.suelto '}'] ∧ ts = cap ++ resto
  | [], _, _, _, h => by simp [captura] at h
  | t :: r, n, cap, resto, h => by
    rw [captura] at h
    split at h
    · next ht => simp at h; obtain ⟨rfl, rfl⟩ := h; exact ⟨[], by simp [ht.1], rfl⟩
    · obtain ⟨⟨c, q⟩, h', e⟩ := Option.map_eq_some_iff.mp h
      simp at e; obtain ⟨rfl, rfl⟩ := e
      have : ∃ m, captura (.cuerpo m) r = some (c, q) := by
        split at h'
        · exact ⟨_, h'⟩
        · split at h' <;> exact ⟨_, h'⟩
      obtain ⟨m, hm⟩ := this
      obtain ⟨c', rfl, rfl⟩ := captura_cuerpo hm
      exact ⟨t :: c', rfl, rfl⟩

theorem captura_antes : ∀ {ts : List Trozo} {cap resto : List Trozo},
    captura .antes ts = some (cap, resto) →
      ∃ c, saltaBlancos cap = .suelto '{' :: (c ++ [.suelto '}']) ∧ ts = cap ++ resto
  | [], _, _, h => by simp [captura] at h
  | t :: r, cap, resto, h => by
    rw [captura] at h
    split at h
    · next ht =>
      obtain ⟨⟨c, q⟩, h', e⟩ := Option.map_eq_some_iff.mp h
      simp at e; obtain ⟨rfl, rfl⟩ := e
      obtain ⟨c', e, rfl⟩ := captura_antes h'
      refine ⟨c', ?_, rfl⟩
      simp only [saltaBlancos] at e ⊢
      rw [List.dropWhile_cons, ite_eq_left ht, e]
    · next ht =>
      split at h
      · next hl =>
        obtain ⟨⟨c, q⟩, h', e⟩ := Option.map_eq_some_iff.mp h
        simp at e; obtain ⟨rfl, rfl⟩ := e
        obtain ⟨c', rfl, rfl⟩ := captura_cuerpo h'
        refine ⟨c', ?_, rfl⟩
        rw [saltaBlancos, List.dropWhile_cons, ite_eq_right ht, hl]
      · simp at h

/-- Lo que captura el lexer es justo lo que espera `loop_run`: `text_matching_paren` encuentra
el cierre de la cabecera, y lo siguiente que no es un espacio abre el cuerpo, que acaba en la
última llave. La rama «no pasa» de `loop_run` no se alcanza nunca. -/
theorem captura_ok : ∀ {ts : List Trozo} {n : Nat} {cap resto : List Trozo}, 1 ≤ n →
    captura (.cabecera n) ts = some (cap, resto) →
      ts = cap ++ resto ∧ ∃ cab tras cuerpo, cierre n cap = some (cab, tras) ∧
        cap = cab ++ .suelto ')' :: tras ∧
        saltaBlancos tras = .suelto '{' :: (cuerpo ++ [.suelto '}'])
  | [], _, _, _, _, h => by simp [captura] at h
  | t :: r, n, cap, resto, hn, h => by
    rw [captura] at h
    obtain ⟨⟨c, q⟩, h', e⟩ := Option.map_eq_some_iff.mp h
    simp at e; obtain ⟨rfl, rfl⟩ := e
    by_cases hc : t = .suelto ')' ∧ n = 1
    · obtain ⟨rfl, rfl⟩ := hc
      simp at h'
      obtain ⟨c', e, rfl⟩ := captura_antes h'
      exact ⟨rfl, [], c, c', by simp [cierre], rfl, e⟩
    · have : ∃ m, 1 ≤ m ∧ captura (.cabecera m) r = some (c, q) ∧
          m = (if t = .suelto '(' then n + 1 else if t = .suelto ')' then n - 1 else n) := by
        by_cases h1 : t = .suelto '('
        · rw [ite_eq_left h1] at h'; exact ⟨n + 1, by omega, h', by rw [ite_eq_left h1]⟩
        · rw [ite_eq_right h1] at h'
          by_cases h2 : t = .suelto ')'
          · have h3 : n ≠ 1 := fun h => hc ⟨h2, h⟩
            rw [ite_eq_left h2, ite_eq_right h3] at h'
            exact ⟨n - 1, by omega, h', by rw [ite_eq_right h1, ite_eq_left h2]⟩
          · rw [ite_eq_right h2] at h'
            exact ⟨n, hn, h', by rw [ite_eq_right h1, ite_eq_right h2]⟩
      obtain ⟨m, hm, h'', em⟩ := this
      obtain ⟨rfl, cab, tras, cue, h1, h2, h3⟩ := captura_ok hm h''
      refine ⟨rfl, t :: cab, tras, cue, ?_, by rw [h2]; rfl, h3⟩
      rw [cierre, ite_eq_right hc]
      simp only
      rw [← em, h1]; rfl

/-- La cabecera, el cuerpo y lo que sigue al `for` se leen igual por separado. -/
theorem captura_bien {ts cap resto cab tras : List Trozo} (hb : Bien ts) (he : ts = cap ++ resto)
    (hc : cap = cab ++ .suelto ')' :: tras) :
    Bien resto ∧ Bien cab ∧ Bien (saltaBlancos tras) := by
  subst he
  obtain ⟨h1, h2⟩ := corte hb
  rw [hc] at h1
  obtain ⟨h3, h4⟩ := corte h1
  have h5 := (bien_cons.mp h4).2
  rw [← List.takeWhile_append_dropWhile (p := blanco) (l := tras)] at h5
  exact ⟨h2, h3, (corte h5).2⟩

/-! ## `text_join_lines` -/

/-- Con una comilla sin cerrar se para: el resto queda como estaba. -/
def une (n : Int) : List Trozo → List Trozo
  | [] => []
  | .cita q d :: r => .cita q d :: une n r
  | .suelto c :: r =>
    if esComilla c then .suelto c :: r
    else
      let n := n + (if c = '{' then 1 else 0) - (if c = '}' then 1 else 0)
      .suelto (if c = '\n' ∧ n ≤ 0 then ' ' else c) :: une n r

/-- Unir las líneas de una lista no crea ni rompe comentarios, y solo toca los espacios. -/
theorem une_ok : ∀ (ts : List Trozo) (n : Int), Bien ts →
    Bien (une n ts) ∧ (une n ts).filter (!blanco ·) = ts.filter (!blanco ·)
  | [], _, h => ⟨h, rfl⟩
  | .cita q d :: r, n, h => by
    obtain ⟨hc, h⟩ := bien_cons.mp h
    obtain ⟨h1, h2⟩ := une_ok r n h
    exact ⟨bien_cons.mpr ⟨hc, h1⟩, by simp only [une, List.filter_cons, h2]⟩
  | .suelto c :: r, n, h => by
    rw [une]
    split
    · exact ⟨h, rfl⟩
    · next hq =>
      dsimp only
      generalize n + (if c = '{' then 1 else 0) - (if c = '}' then 1 else 0) = m
      obtain ⟨h1, h2⟩ := une_ok r m (bien_cons.mp h).2
      split
      · next hn =>
        obtain ⟨rfl, _⟩ := hn
        refine ⟨bien_cons.mpr ⟨fun h => by simp [esComilla] at h, h1⟩, ?_⟩
        have e1 : blanco (.suelto ' ') = true := by decide
        have e2 : blanco (.suelto '\n') = true := by decide
        simp [List.filter_cons, e1, e2, h2]
      · exact ⟨bien_cons.mpr ⟨fun h => absurd h hq, h1⟩, by simp only [List.filter_cons, h2]⟩

end Texto
