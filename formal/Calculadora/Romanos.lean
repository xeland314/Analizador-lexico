import Calculadora.Bases
/-!
# Números romanos

Modelo de `src/math/romans/romans.c` y del patrón `ROMANO` de `src/language/lexer.l`.
-/
namespace Romanos

/-! ## El lector: `roman_to_u64` -/

/-- Un paso del bucle, con estado `(total, anterior)`. -/
def paso (s : Nat × Nat) (v : Nat) : Nat × Nat :=
  (if s.2 < v then s.1 + v - 2 * s.2 else s.1 + v, v)

def leer (vs : List Nat) : Nat := (vs.foldl paso (0, 0)).1

def maxU64 : Nat := 2 ^ 64 - 1

/-- El mismo bucle con la salida por saturación. -/
def leerU64 : Nat → Nat → List Nat → Nat
  | t, _, [] => t
  | t, a, v :: r =>
    if t > maxU64 - v then maxU64
    else leerU64 (if a < v then t + v - 2 * a else t + v) v r

/-- Si la suma de los símbolos cabe en 64 bits, no satura. -/
theorem leerU64_eq : ∀ (vs : List Nat) (t a : Nat), t + vs.sum ≤ maxU64 →
    leerU64 t a vs = (vs.foldl paso (t, a)).1
  | [], _, _, _ => rfl
  | v :: r, t, a, h => by
    simp only [List.sum_cons] at h
    rw [leerU64, ite_eq_right (by omega), leerU64_eq r _ v (by split <;> omega)]
    rfl

/-- Valor de cada símbolo del alfabeto extendido; `none` para los ajenos, que se ignoran. -/
def valorLetra (c : Char) : Option Nat :=
  match c.toUpper with
  | 'Y' => some 100000000 | 'W' => some 50000000 | 'U' => some 10000000
  | 'T' => some 5000000   | 'S' => some 1000000  | 'R' => some 500000
  | 'Q' => some 100000    | 'P' => some 50000    | 'O' => some 10000
  | 'N' => some 5000      | 'M' => some 1000     | 'D' => some 500
  | 'C' => some 100       | 'L' => some 50       | 'X' => some 10
  | 'V' => some 5         | 'I' => some 1        | _ => none

theorem valorLetra_mem {c : Char} {v : Nat} (h : valorLetra c = some v) :
    v ∈ [100000000, 50000000, 10000000, 5000000, 1000000, 500000, 100000, 50000, 10000, 5000,
      1000, 500, 100, 50, 10, 5, 1] := by
  unfold valorLetra at h
  split at h <;> simp at h <;> subst h <;> decide

/-- `total -= 2 * anterior` nunca baja de cero, valga lo que valga `total`: un símbolo mayor
que otro vale al menos el doble. -/
theorem sin_desborde_inferior {c c' : Char} {a v : Nat} (h : valorLetra c = some a)
    (h' : valorLetra c' = some v) (hv : a < v) (t : Nat) : 2 * a ≤ t + v := by
  have : ∀ a ∈ [100000000, 50000000, 10000000, 5000000, 1000000, 500000, 100000, 50000, 10000,
      5000, 1000, 500, 100, 50, 10, 5, 1], ∀ v ∈ [100000000, 50000000, 10000000, 5000000,
      1000000, 500000, 100000, 50000, 10000, 5000, 1000, 500, 100, 50, 10, 5, 1],
      a < v → 2 * a ≤ v := by decide +kernel
  have := this a (valorLetra_mem h) v (valorLetra_mem h') hv
  omega

/-- `anterior ≤ total`, en cambio, no es un invariante: tras `IV`, `total` es 4 y `anterior` 5. -/
theorem anterior_puede_superar_total : [1, 5].foldl paso (0, 0) = (4, 5) := by decide

def romanoAU64 (s : List Char) : Nat := leerU64 0 0 (s.filterMap valorLetra)

/-! ## Una cifra decimal en romano -/

/-- Valores de los símbolos con que se escribe la cifra `d` en la posición de unidad `u`. -/
def cifra (u : Nat) : Nat → List Nat
  | 1 => [u] | 2 => [u, u] | 3 => [u, u, u] | 4 => [u, 5 * u] | 5 => [5 * u]
  | 6 => [5 * u, u] | 7 => [5 * u, u, u] | 8 => [5 * u, u, u, u] | 9 => [u, 10 * u]
  | _ => []

/-- Leer una cifra suma su valor si lo anterior era de una posición superior. -/
theorem leer_cifra {u d : Nat} (t a : Nat) (hu : 0 < u) (hd : d < 10)
    (ha : a = 0 ∨ 10 * u ≤ a) :
    ∃ a', (cifra u d).foldl paso (t, a) = (t + d * u, a') ∧ (a' = 0 ∨ u ≤ a') := by
  have : d = 0 ∨ d = 1 ∨ d = 2 ∨ d = 3 ∨ d = 4 ∨ d = 5 ∨ d = 6 ∨ d = 7 ∨ d = 8 ∨ d = 9 := by
    omega
  rcases this with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
    simp only [cifra, List.foldl_cons, List.foldl_nil, paso] <;>
    refine ⟨_, Prod.ext ?_ rfl, ?_⟩ <;> (try dsimp only) <;> (repeat' split) <;> omega

theorem sum_cifra_le (u : Nat) {d : Nat} (hd : d < 10) : (cifra u d).sum ≤ 11 * u := by
  have : d = 0 ∨ d = 1 ∨ d = 2 ∨ d = 3 ∨ d = 4 ∨ d = 5 ∨ d = 6 ∨ d = 7 ∨ d = 8 ∨ d = 9 := by
    omega
  rcases this with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
    simp [cifra] <;> omega

/-! ## Literales `r"..."`: el alfabeto extendido -/

/-- Las diez alternativas de `ac|ab|b?a{0,3}`, numeradas por la cifra que representan. -/
def patron (a b c : Char) : Nat → List Char
  | 1 => [a] | 2 => [a, a] | 3 => [a, a, a] | 4 => [a, b] | 5 => [b]
  | 6 => [b, a] | 7 => [b, a, a] | 8 => [b, a, a, a] | 9 => [a, c]
  | _ => []

/-- Los símbolos de cada posición, de cien millones a unidades. La primera solo admite
`Y{0,3}`, así que sus otros dos símbolos no se usan. -/
def posiciones : List (Char × Char × Char) :=
  [('Y', '-', '-'), ('U', 'W', 'Y'), ('S', 'T', 'U'), ('Q', 'R', 'S'), ('O', 'P', 'Q'),
   ('M', 'N', 'O'), ('C', 'D', 'M'), ('X', 'L', 'C'), ('I', 'V', 'X')]

/-- Una elección de alternativa por cada posición del patrón `ROMANO`. -/
def Admisible (ds : List Nat) : Prop :=
  ds.length = 9 ∧ (∀ d ∈ ds, d < 10) ∧ ∀ d ∈ ds.head?, d < 4

/-- El texto entre comillas que corresponde a esa elección. -/
def literal (ds : List Nat) : List Char :=
  (List.zipWith (fun p d => patron p.1 p.2.1 p.2.2 d) posiciones ds).flatten

def cifras : List Nat → List Nat
  | [] => []
  | d :: r => cifra (10 ^ r.length) d ++ cifras r

theorem leer_cifras : ∀ (ds : List Nat) (t a : Nat), (∀ d ∈ ds, d < 10) →
    (a = 0 ∨ 10 ^ ds.length ≤ a) →
    ((cifras ds).foldl paso (t, a)).1 = ds.foldl (fun v d => v * 10 + d) 0 + t
  | [], t, a, _, _ => by simp [cifras]
  | d :: r, t, a, h, ha => by
    have hu : 0 < 10 ^ r.length := Nat.pow_pos (by omega)
    obtain ⟨a', e, ha'⟩ := leer_cifra t a hu (h d (by simp))
      (by simpa [Nat.pow_succ, Nat.mul_comm] using ha)
    rw [cifras, List.foldl_append, e,
      leer_cifras r _ a' (fun x hx => h x (List.mem_cons_of_mem _ hx)) ha']
    have aux : ∀ (l : List Nat) (v : Nat), l.foldl (fun v d => v * 10 + d) v =
        v * 10 ^ l.length + l.foldl (fun v d => v * 10 + d) 0 := by
      intro l
      induction l with
      | nil => simp
      | cons x l ih =>
        intro v
        simp only [List.foldl_cons, List.length_cons]
        rw [ih (v * 10 + x), ih (0 * 10 + x), Nat.pow_succ]
        simp only [Nat.add_mul, Nat.mul_assoc, Nat.mul_comm 10, Nat.zero_mul, Nat.zero_add]
        omega
    simp only [List.foldl_cons]
    rw [aux r (0 * 10 + d)]
    simp only [Nat.zero_mul, Nat.zero_add]
    omega

theorem sum_cifras_le : ∀ (ds : List Nat), (∀ d ∈ ds, d < 10) →
    (cifras ds).sum ≤ 2 * 10 ^ ds.length
  | [], _ => by simp [cifras]
  | d :: r, h => by
    have h1 := sum_cifra_le (10 ^ r.length) (h d (by simp))
    have h2 := sum_cifras_le r (fun x hx => h x (List.mem_cons_of_mem _ hx))
    simp only [cifras, List.sum_append, List.length_cons, Nat.pow_succ]
    omega

theorem patron_valor :
    (∀ d < 4, (patron 'Y' '-' '-' d).filterMap valorLetra = cifra (10 ^ 8) d) ∧
    (∀ d < 10, (patron 'U' 'W' 'Y' d).filterMap valorLetra = cifra (10 ^ 7) d) ∧
    (∀ d < 10, (patron 'S' 'T' 'U' d).filterMap valorLetra = cifra (10 ^ 6) d) ∧
    (∀ d < 10, (patron 'Q' 'R' 'S' d).filterMap valorLetra = cifra (10 ^ 5) d) ∧
    (∀ d < 10, (patron 'O' 'P' 'Q' d).filterMap valorLetra = cifra (10 ^ 4) d) ∧
    (∀ d < 10, (patron 'M' 'N' 'O' d).filterMap valorLetra = cifra (10 ^ 3) d) ∧
    (∀ d < 10, (patron 'C' 'D' 'M' d).filterMap valorLetra = cifra (10 ^ 2) d) ∧
    (∀ d < 10, (patron 'X' 'L' 'C' d).filterMap valorLetra = cifra (10 ^ 1) d) ∧
    (∀ d < 10, (patron 'I' 'V' 'X' d).filterMap valorLetra = cifra (10 ^ 0) d) := by
  decide +kernel

/-- Todo literal que acepta el lexer vale lo que dicen sus cifras. La comilla de cierre, que
también llega a `roman_to_u64`, no molesta. -/
theorem valor_literal {ds : List Nat} (h : Admisible ds) :
    romanoAU64 (literal ds ++ ['"']) = Bases.valor 10 ds := by
  obtain ⟨hl, hlt, hh⟩ := h
  have e : (literal ds ++ ['"']).filterMap valorLetra = cifras ds := by
    match ds, hl with
    | [d8, d7, d6, d5, d4, d3, d2, d1, d0], _ =>
      simp only [List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq] at hlt
      obtain ⟨_, h7, h6, h5, h4, h3, h2, h1, h0⟩ := hlt
      have h8 : d8 < 4 := hh d8 (by simp)
      obtain ⟨p8, p7, p6, p5, p4, p3, p2, p1, p0⟩ := patron_valor
      have hq : [('"' : Char)].filterMap valorLetra = [] := by decide +kernel
      simp only [literal, posiciones, List.zipWith, List.flatten_cons, List.flatten_nil,
        List.filterMap_append, List.append_nil, hq, p8 d8 h8, p7 d7 h7, p6 d6 h6, p5 d5 h5,
        p4 d4 h4, p3 d3 h3, p2 d2 h2, p1 d1 h1, p0 d0 h0, cifras, List.length_cons,
        List.length_nil, Nat.zero_add, Nat.reduceAdd, List.append_assoc]
  have hs := sum_cifras_le ds hlt
  rw [hl] at hs
  rw [romanoAU64, e, leerU64_eq _ _ _ (by simp only [maxU64]; omega),
    leer_cifras ds 0 0 hlt (.inl rfl)]
  rfl

/-- Las nueve cifras decimales de `n`. -/
def cifrasDe (n : Nat) : List Nat :=
  [n / 10 ^ 8, n / 10 ^ 7 % 10, n / 10 ^ 6 % 10, n / 10 ^ 5 % 10, n / 10 ^ 4 % 10,
   n / 10 ^ 3 % 10, n / 10 ^ 2 % 10, n / 10 % 10, n % 10]

theorem cifrasDe_admisible {n : Nat} (h : n ≤ 399999999) : Admisible (cifrasDe n) := by
  refine ⟨rfl, ?_, ?_⟩ <;> simp [cifrasDe] <;> omega

/-- Todo entero de 0 a 399 999 999 tiene un literal, y al leerlo se recupera. -/
theorem literal_ida_y_vuelta {n : Nat} (h : n ≤ 399999999) :
    romanoAU64 (literal (cifrasDe n) ++ ['"']) = n := by
  rw [valor_literal (cifrasDe_admisible h)]
  simp only [Bases.valor, cifrasDe, List.foldl_cons, List.foldl_nil]
  omega

/-- Y ese literal es el único: el lexer no acepta dos escrituras del mismo número, ni
ninguno mayor que 399 999 999. -/
theorem literal_unico {ds : List Nat} (h : Admisible ds) :
    romanoAU64 (literal ds ++ ['"']) ≤ 399999999 ∧
      ds = cifrasDe (romanoAU64 (literal ds ++ ['"'])) := by
  rw [valor_literal h]
  obtain ⟨hl, hlt, hh⟩ := h
  match ds, hl with
  | [d8, d7, d6, d5, d4, d3, d2, d1, d0], _ =>
    simp only [List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq] at hlt
    have h8 : d8 < 4 := hh d8 (by simp)
    simp only [Bases.valor, cifrasDe, List.foldl_cons, List.foldl_nil, List.cons.injEq,
      and_true]
    omega

/-- Lo que entrega el lexer para `r"..."`: el patrón `NULLA` vale 0; el resto, `roman_to_u64`. -/
def valorTexto (s : List Char) : Nat :=
  if s.map Char.toUpper = ['N', 'U', 'L', 'L', 'A'] then 0 else romanoAU64 (s ++ ['"'])

theorem patron_letras : ∀ p ∈ posiciones, ∀ d < 10, 'A' ∉ (patron p.1 p.2.1 p.2.2 d).map Char.toUpper := by
  decide +kernel

/-- `NULLA` no choca con ningún literal admisible: la `A` no es un símbolo. -/
theorem nulla_no_choca {ds : List Nat} (h : Admisible ds) :
    (literal ds).map Char.toUpper ≠ ['N', 'U', 'L', 'L', 'A'] := by
  intro e
  have ha : 'A' ∈ (literal ds).map Char.toUpper := by rw [e]; decide
  obtain ⟨c, hc, hA⟩ := List.mem_map.mp ha
  obtain ⟨l, hl, hcl⟩ := List.mem_flatten.mp hc
  rw [← List.map_uncurry_zip_eq_zipWith] at hl
  obtain ⟨⟨p, d⟩, hpd, rfl⟩ := List.mem_map.mp hl
  have hz := List.of_mem_zip hpd
  exact patron_letras p hz.1 d (h.2.1 d hz.2) (List.mem_map.mpr ⟨c, hcl, hA⟩)

/-! ## El escritor: `roman_format_lines` -/

def tabla : List (Nat × List Char) :=
  [(1000, ['M']), (900, ['C', 'M']), (500, ['D']), (400, ['C', 'D']), (100, ['C']),
   (90, ['X', 'C']), (50, ['L']), (40, ['X', 'L']), (10, ['X']), (9, ['I', 'X']),
   (5, ['V']), (4, ['I', 'V']), (1, ['I'])]

/-- `grupo`: resta cada valor de la tabla mientras quepa (`n / v` veces). -/
def voraz : List (Nat × List Char) → Nat → List Char
  | [], _ => []
  | (v, s) :: r, n => (List.replicate (n / v) s).flatten ++ voraz r (n % v)

def grupo (n : Nat) : List Char := voraz tabla n

theorem grupo_bajo : ∀ a < 10, ∀ b < 100, voraz tabla.tail (100 * a + b) =
    patron 'C' 'D' 'M' a ++ patron 'X' 'L' 'C' (b / 10) ++ patron 'I' 'V' 'X' (b % 10) := by
  decide +kernel

/-- El algoritmo voraz escribe cifra a cifra. -/
theorem grupo_patron {n : Nat} (h : n < 4000) : grupo n =
    patron 'M' 'N' 'O' (n / 1000) ++ patron 'C' 'D' 'M' (n / 100 % 10) ++
      patron 'X' 'L' 'C' (n / 10 % 10) ++ patron 'I' 'V' 'X' (n % 10) := by
  have hm : ∀ a < 4, (List.replicate a ['M']).flatten = patron 'M' 'N' 'O' a := by decide +kernel
  have hb := grupo_bajo (n / 100 % 10) (by omega) (n % 100) (by omega)
  have e : 100 * (n / 100 % 10) + n % 100 = n % 1000 := by omega
  have e1 : n % 100 / 10 = n / 10 % 10 := by omega
  have e2 : n % 100 % 10 = n % 10 := by omega
  rw [e, e1, e2] at hb
  show (List.replicate (n / 1000) ['M']).flatten ++ voraz tabla.tail (n % 1000) = _
  rw [hm _ (by omega), hb]
  simp only [List.append_assoc]

theorem grupo_cifras (n : Nat) (h : n < 4000) : (grupo n).filterMap valorLetra =
    cifra 1000 (n / 1000) ++ cifra 100 (n / 100 % 10) ++ cifra 10 (n / 10 % 10) ++
      cifra 1 (n % 10) := by
  obtain ⟨_, _, _, _, _, p3, p2, p1, p0⟩ := patron_valor
  rw [grupo_patron h]
  simp only [List.filterMap_append]
  rw [p3 _ (by omega), p2 _ (by omega), p1 _ (by omega), p0 _ (by omega)]

/-- `char g[16]` basta para cualquier grupo; los menores de 1000 usan 12 letras o menos. -/
theorem grupo_length (n : Nat) (h : n < 4000) :
    (grupo n).length ≤ 15 ∧ (n < 1000 → (grupo n).length ≤ 12) := by
  have h4 : ∀ a b c, ∀ d < 10, (patron a b c d).length ≤ 4 ∧ (d < 4 → (patron a b c d).length = d) := by
    intro a b c d hd
    have : d = 0 ∨ d = 1 ∨ d = 2 ∨ d = 3 ∨ d = 4 ∨ d = 5 ∨ d = 6 ∨ d = 7 ∨ d = 8 ∨ d = 9 := by
      omega
    rcases this with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> simp [patron]
  have h3 := (h4 'M' 'N' 'O' (n / 1000) (by omega)).2 (by omega)
  have h2 := (h4 'C' 'D' 'M' (n / 100 % 10) (by omega)).1
  have h1 := (h4 'X' 'L' 'C' (n / 10 % 10) (by omega)).1
  have h0 := (h4 'I' 'V' 'X' (n % 10) (by omega)).1
  rw [grupo_patron h]
  simp only [List.length_append]
  omega

/-- Grupos de tres cifras, del más alto al más bajo; uno solo por debajo de 4000. -/
def grupos (n : Nat) : List Nat := if n < 4000 then [n] else Bases.digitos 1000 n

/-- La línea de letras (sin signo). -/
def letras (n : Nat) : List Char := if n = 0 then ['N', 'U', 'L', 'L', 'A'] else ((grupos n).map grupo).flatten

/-- Largo de cada línea de rayas, de arriba abajo: `ancho[k]` para `k = niveles … 1`. -/
def anchos (w : Nat) : List (List Char) → List Nat
  | [] => []
  | [_] => []
  | g :: g' :: r => (w + g.length) :: anchos (w + g.length) (g' :: r)

def rayas (n : Nat) : List Nat := anchos 0 ((grupos n).map grupo)

/-! ## Leer lo impreso -/

/-- Quien lee cuenta, sobre cada letra, cuántas líneas de rayas la cubren. -/
def columnas (rs : List Nat) : Nat → List Char → List (Char × Nat)
  | _, [] => []
  | j, c :: r => (c, rs.countP (j < ·)) :: columnas rs (j + 1) r

/-- Cada raya multiplica la letra por 1000. -/
def valorGlifo (g : Char × Nat) : Option Nat := (valorLetra g.1).map (· * 1000 ^ g.2)

def leerImpreso (ls : List Char) (rs : List Nat) : Nat :=
  leer ((columnas rs 0 ls).filterMap valorGlifo)

/-- Las letras con el nivel que les corresponde. -/
def conNiveles : List (List Char) → List (Char × Nat)
  | [] => []
  | g :: r => g.map (·, r.length) ++ conNiveles r

theorem columnas_append (rs : List Nat) : ∀ (a b : List Char) (j : Nat),
    columnas rs j (a ++ b) = columnas rs j a ++ columnas rs (j + a.length) b
  | [], b, j => by simp [columnas]
  | c :: a, b, j => by
    simp only [List.cons_append, columnas, columnas_append rs a b (j + 1), List.length_cons]
    rw [Nat.add_right_comm, Nat.add_assoc]

theorem columnas_const {rs : List Nat} {k : Nat} : ∀ (g : List Char) (j : Nat),
    (∀ i, j ≤ i → i < j + g.length → rs.countP (i < ·) = k) →
    columnas rs j g = g.map (·, k)
  | [], _, _ => rfl
  | c :: g, j, h => by
    simp only [columnas, List.map_cons]
    rw [h j (Nat.le_refl _) (by simp),
      columnas_const g (j + 1) (fun i h1 h2 => h i (by omega) (by simp; omega))]

theorem columnas_cons {w : Nat} {rs : List Nat} : ∀ (s : List Char) (j : Nat), w ≤ j →
    columnas (w :: rs) j s = columnas rs j s
  | [], _, _ => rfl
  | c :: s, j, h => by
    simp only [columnas]
    rw [columnas_cons s (j + 1) (Nat.le_succ_of_le h)]
    rw [List.countP_cons_of_neg (by simp; omega)]

theorem anchos_length : ∀ (gs : List (List Char)) (w : Nat),
    (anchos w gs).length = gs.length - 1
  | [], _ => rfl
  | [_], _ => rfl
  | g :: g' :: r, w => by simp [anchos, anchos_length (g' :: r)]

theorem anchos_ge : ∀ (gs : List (List Char)) (w : Nat), ∀ x ∈ anchos w gs, w ≤ x
  | [], _, x, h => by simp [anchos] at h
  | [_], _, x, h => by simp [anchos] at h
  | g :: g' :: r, w, x, h => by
    rcases List.mem_cons.mp h with rfl | h
    · omega
    · have := anchos_ge (g' :: r) _ x h; omega

/-- La alineación es correcta: sobre cada letra hay tantas rayas como su nivel. -/
theorem alineacion : ∀ (gs : List (List Char)) (w : Nat),
    columnas (anchos w gs) w gs.flatten = conNiveles gs
  | [], _ => rfl
  | [g], w => by
    simp only [anchos, conNiveles, List.flatten_cons, List.flatten_nil, List.append_nil,
      List.length_nil]
    exact columnas_const g w (fun _ _ _ => rfl)
  | g :: g' :: r, w => by
    rw [List.flatten_cons, columnas_append, conNiveles, ← alineacion (g' :: r) (w + g.length)]
    congr 1
    · apply columnas_const
      intro i _ hi
      have : (anchos w (g :: g' :: r)).countP (i < ·) = (anchos w (g :: g' :: r)).length := by
        rw [List.countP_eq_length]
        intro x hx
        rcases List.mem_cons.mp hx with rfl | hx
        · simpa using hi
        · have := anchos_ge _ _ x hx
          simp; omega
      rw [this, anchos_length]; rfl
    · exact columnas_cons _ _ (Nat.le_refl _)

/-! ## Ida y vuelta de lo impreso -/

theorem cifra_mul (u c d : Nat) : (cifra u d).map (· * c) = cifra (u * c) d := by
  unfold cifra; split <;> simp [Nat.mul_assoc]

theorem glifos_grupo (g : List Char) (k : Nat) :
    (g.map (·, k)).filterMap valorGlifo = (g.filterMap valorLetra).map (· * 1000 ^ k) := by
  induction g with
  | nil => rfl
  | cons c g ih =>
    cases h : valorLetra c <;>
      simp [valorGlifo, h] <;> simpa [valorGlifo] using ih

theorem leer_grupo {m k : Nat} (t a : Nat)
    (h : (a = 0 ∧ m < 4000) ∨ (m < 1000 ∧ (a = 0 ∨ 1000 ^ (k + 1) ≤ a))) :
    ∃ a', (((grupo m).map (·, k)).filterMap valorGlifo).foldl paso (t, a) =
      (t + m * 1000 ^ k, a') ∧ (a' = 0 ∨ 1000 ^ k ≤ a') := by
  have hm : m < 4000 := by omega
  have hc : 0 < 1000 ^ k := Nat.pow_pos (by omega)
  rw [glifos_grupo, grupo_cifras m hm]
  simp only [List.map_append, cifra_mul, List.foldl_append]
  rw [Nat.pow_succ] at h
  generalize 1000 ^ k = c at *
  have h3 : ∃ a', (cifra (1000 * c) (m / 1000)).foldl paso (t, a) =
      (t + m / 1000 * (1000 * c), a') ∧ (a' = 0 ∨ 1000 * c ≤ a') := by
    by_cases hs : m < 1000
    · rw [Nat.div_eq_of_lt hs]
      exact ⟨a, by simp [cifra], by omega⟩
    · exact leer_cifra t a (by omega) (by omega) (.inl (by omega))
  obtain ⟨a3, e3, h3⟩ := h3
  obtain ⟨a2, e2, h2⟩ := leer_cifra (u := 100 * c) (d := m / 100 % 10)
    (t + m / 1000 * (1000 * c)) a3 (by omega) (by omega) (by omega)
  obtain ⟨a1, e1, h1⟩ := leer_cifra (u := 10 * c) (d := m / 10 % 10) _ a2
    (by omega) (by omega) (by omega)
  obtain ⟨a0, e0, h0⟩ := leer_cifra (u := 1 * c) (d := m % 10) _ a1
    (by omega) (by omega) (by omega)
  refine ⟨a0, ?_, by omega⟩
  rw [e3, e2, e1, e0]
  congr 1
  have : m = m / 1000 * 1000 + m / 100 % 10 * 100 + m / 10 % 10 * 10 + m % 10 := by omega
  conv => rhs; rw [this]
  simp only [Nat.add_mul, Nat.mul_assoc, Nat.one_mul, Nat.add_assoc]

/-- Entre grupos nunca se resta: el lector de izquierda a derecha sirve para el número entero. -/
theorem leer_niveles : ∀ (ms : List Nat) (t a : Nat), (∀ m ∈ ms, m < 1000) →
    (a = 0 ∨ 1000 ^ ms.length ≤ a) →
    (((conNiveles (ms.map grupo)).filterMap valorGlifo).foldl paso (t * 1000 ^ ms.length, a)).1 =
      ms.foldl (fun v d => v * 1000 + d) t
  | [], t, a, _, _ => by simp [conNiveles]
  | m :: r, t, a, h, ha => by
    obtain ⟨a', e, ha'⟩ := leer_grupo (m := m) (k := r.length) (t * 1000 ^ (r.length + 1)) a
      (.inr ⟨h m (by simp), ha⟩)
    simp only [List.map_cons, conNiveles, List.length_map, List.filterMap_append,
      List.foldl_append, List.length_cons, List.foldl_cons]
    rw [e]
    have : t * 1000 ^ (r.length + 1) + m * 1000 ^ r.length =
        (t * 1000 + m) * 1000 ^ r.length := by
      rw [Nat.pow_succ, Nat.add_mul, Nat.mul_assoc, Nat.mul_comm 1000]
    rw [this]
    exact leer_niveles r _ a' (fun x hx => h x (List.mem_cons_of_mem _ hx)) ha'

/-- Ida y vuelta: las letras y las rayas impresas determinan el número, para todo `n > 0`. -/
theorem impreso_ida_y_vuelta {n : Nat} (hn : 0 < n) : leerImpreso (letras n) (rayas n) = n := by
  rw [leerImpreso, letras, ite_eq_right (by omega), rayas, alineacion, grupos]
  split
  · next h =>
    obtain ⟨a', e, _⟩ := leer_grupo (m := n) (k := 0) 0 0 (.inl ⟨rfl, h⟩)
    simp only [List.map_cons, List.map_nil, conNiveles, List.length_nil, List.append_nil, leer]
    rw [e]; simp
  · have := leer_niveles (Bases.digitos 1000 n) 0 0 (Bases.digitos_lt (by omega) n) (.inl rfl)
    rw [Nat.zero_mul] at this
    rw [leer, this]
    exact Bases.valor_digitos 1000 n

/-- Por debajo de 4000 lo impreso se puede volver a teclear tal cual como `r"..."`. -/
theorem clasico_ida_y_vuelta :
    ∀ n < 4000, 0 < n → rayas n = [] ∧ letras n = literal (cifrasDe n) ∧
      romanoAU64 (letras n ++ ['"']) = n := by
  intro n h h0
  have e : letras n = literal (cifrasDe n) := by
    have z8 : n / 10 ^ 8 = 0 := by omega
    have z7 : n / 10 ^ 7 % 10 = 0 := by omega
    have z6 : n / 10 ^ 6 % 10 = 0 := by omega
    have z5 : n / 10 ^ 5 % 10 = 0 := by omega
    have z4 : n / 10 ^ 4 % 10 = 0 := by omega
    have z3 : n / 10 ^ 3 % 10 = n / 1000 := by omega
    rw [letras, ite_eq_right (by omega), grupos, ite_eq_left h]
    simp only [cifrasDe, z8, z7, z6, z5, z4, z3, literal, posiciones, List.zipWith,
      List.map_cons, List.map_nil, List.flatten_cons, List.flatten_nil, List.append_nil,
      grupo_patron h, List.append_assoc]
    rfl
  exact ⟨by simp [rayas, grupos, h, anchos], e, by rw [e]; exact literal_ida_y_vuelta (by omega)⟩

/-- También el 0, que se imprime `NULLA`: de 0 a 3999 lo impreso se teclea tal cual. -/
theorem texto_ida_y_vuelta (n : Nat) (h : n < 4000) : valorTexto (letras n) = n := by
  rcases Nat.eq_zero_or_pos n with rfl | h0
  · decide +kernel
  · obtain ⟨_, e, v⟩ := clasico_ida_y_vuelta n h h0
    rw [valorTexto, ite_eq_right (by rw [e]; exact nulla_no_choca (cifrasDe_admisible (by omega))), v]

/-- Por eso no se imprime solo `N`: en el alfabeto extendido es 5000. -/
theorem n_sola_es_5000 : valorTexto ['N'] = 5000 := by decide +kernel

/-- Sin las rayas, las letras solas son ambiguas. -/
theorem las_rayas_importan : letras 4000 = letras 4 ∧ rayas 4000 ≠ rayas 4 := by
  simp [letras, rayas, grupos, Bases.digitos, anchos]
  decide +kernel

/-! ## Tamaños de `RomanLines` -/

theorem grupos_length {n : Nat} (h : n < 2 ^ 53) : (grupos n).length ≤ 6 := by
  rw [grupos]; split
  · simp
  · exact Bases.digitos_length_le 5 n (by omega)

/-- `ROMAN_MAX_BARS` = 5 basta por debajo de 2^53. -/
theorem max_rayas {n : Nat} (h : n < 2 ^ 53) : (rayas n).length ≤ 5 := by
  have := grupos_length h
  rw [rayas, anchos_length, List.length_map]; omega

/-- Las letras ocupan 72 como mucho: con el signo y el `\0` caben en `ROMAN_LINE` = 128. -/
theorem max_letras {n : Nat} (h : n < 2 ^ 53) : (letras n).length ≤ 72 := by
  have hg := grupos_length h
  rw [letras]; split
  · simp
  · by_cases h4 : n < 4000
    · have := (grupo_length n h4).1
      simp [grupos, h4]; omega
    · have hb : ∀ ms : List Nat, (∀ m ∈ ms, m < 1000) →
          (ms.map grupo).flatten.length ≤ 12 * ms.length := by
        intro ms
        induction ms with
        | nil => simp
        | cons m r ih =>
          intro hm
          have h1 := hm m (by simp)
          have h2 := (grupo_length m (by omega)).2 h1
          have h3 := ih (fun x hx => hm x (List.mem_cons_of_mem _ hx))
          simp only [List.map_cons, List.flatten_cons, List.length_append, List.length_cons]
          omega
      rw [grupos, ite_eq_right h4] at hg ⊢
      have := hb _ (Bases.digitos_lt (by omega) n)
      omega

end Romanos
