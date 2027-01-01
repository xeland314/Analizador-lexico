/-!
# Cambios de base

Modelo de `src/math/base_conversion/base_conv.c` con aritmética exacta: un literal vale
`num / b^k` y el número que se imprime es `w + r/m`, con `r < m`.
-/
namespace Bases

/-! ## Enteros: lista de dígitos -/

/-- Dígitos de `n`, del más significativo al menos (bucle `do … while` de `print_in_base`). -/
def digitos (b n : Nat) : List Nat :=
  if _h : b < 2 ∨ n < b then [n] else digitos b (n / b) ++ [n % b]
termination_by n
decreasing_by exact Nat.div_lt_self (by omega) (by omega)

/-- `value = value * base + d` de `parse_based_literal`. -/
def valor (b : Nat) (ds : List Nat) : Nat := ds.foldl (fun v d => v * b + d) 0

theorem valor_snoc (b : Nat) (ds : List Nat) (d : Nat) :
    valor b (ds ++ [d]) = valor b ds * b + d := by simp [valor]

/-- Imprimir y volver a leer devuelve el mismo número, en cualquier base. -/
theorem valor_digitos (b n : Nat) : valor b (digitos b n) = n := by
  induction n using digitos.induct (b := b) with
  | case1 n h => rw [digitos, dite_eq_left h]; simp [valor]
  | case2 n h ih =>
    rw [digitos, dite_eq_right h, valor_snoc, ih, Nat.mul_comm]
    exact Nat.div_add_mod n b

/-- Todos los dígitos que se imprimen pertenecen a la base. -/
theorem digitos_lt {b : Nat} (hb : 2 ≤ b) (n : Nat) : ∀ d ∈ digitos b n, d < b := by
  induction n using digitos.induct (b := b) with
  | case1 n h => rw [digitos, dite_eq_left h]; simp; omega
  | case2 n h ih =>
    rw [digitos, dite_eq_right h]
    intro d hd
    rcases List.mem_append.mp hd with hd | hd
    · exact ih d hd
    · simp at hd; subst hd; exact Nat.mod_lt _ (by omega)

theorem digitos_ne_nil (b n : Nat) : digitos b n ≠ [] := by
  rw [digitos]; split <;> simp

/-- Un número menor que `b^k` ocupa como mucho `k` cifras. -/
theorem digitos_length_le {b : Nat} :
    ∀ k n, n < b ^ (k + 1) → (digitos b n).length ≤ k + 1 := by
  intro k
  induction k with
  | zero => intro n h; rw [digitos, dite_eq_left (by simp at h; omega)]; simp
  | succ k ih =>
    intro n h
    rw [digitos]
    split
    · simp
    · have : n / b < b ^ (k + 1) :=
        Nat.div_lt_of_lt_mul (by rw [Nat.mul_comm, ← Nat.pow_succ]; exact h)
      have := ih _ this
      simp; omega

/-- Un entero de 64 bits ocupa a lo sumo 64 cifras: `char digits[80]` no se desborda. -/
theorem cabe_en_buffer {b n : Nat} (hb : 2 ≤ b) (hn : n < 2 ^ 64) :
    (digitos b n).length ≤ 64 :=
  digitos_length_le 63 n (Nat.lt_of_lt_of_le hn (Nat.pow_le_pow_left hb 64))

theorem valor_pos {b : Nat} (hb : 0 < b) {ds : List Nat} (h : ∃ d r, ds = d :: r ∧ 0 < d) :
    0 < valor b ds := by
  obtain ⟨d, r, rfl, hd⟩ := h
  have aux : ∀ (l : List Nat) (v : Nat), 0 < v → 0 < l.foldl (fun v d => v * b + d) v := by
    intro l
    induction l with
    | nil => intro v h; exact h
    | cons x l ih => intro v h; exact ih _ (Nat.add_pos_left (Nat.mul_pos h hb) x)
  simp only [valor, List.foldl_cons]
  exact aux r _ (by omega)

/-- El otro sentido: leer y volver a imprimir devuelve las mismas cifras si no hay ceros a la
izquierda. -/
theorem digitos_valor {b : Nat} (hb : 2 ≤ b) :
    ∀ (k : Nat) (ds : List Nat), ds.length = k → (∀ d ∈ ds, d < b) →
      (ds = [0] ∨ ∃ d r, ds = d :: r ∧ 0 < d) → digitos b (valor b ds) = ds := by
  intro k
  induction k with
  | zero =>
    intro ds hl _ hc
    have : ds = [] := List.eq_nil_of_length_eq_zero hl
    subst this; simp at hc
  | succ k ih =>
    intro ds hl hlt hc
    rcases List.eq_nil_or_concat ds with rfl | ⟨xs, d, rfl⟩
    · simp at hl
    · simp only [List.concat_eq_append] at *
      have hd : d < b := hlt d (by simp)
      rw [valor_snoc]
      cases xs with
      | nil => rw [digitos, dite_eq_left (by simp [valor]; omega)]; simp [valor]
      | cons x xs =>
        have hx : 0 < x := by
          rcases hc with hc | ⟨_, _, h, h0⟩
          · simp at hc
          · simp at h; omega
        have hv : 0 < valor b (x :: xs) := valor_pos (by omega) ⟨x, xs, rfl, hx⟩
        have hge : b ≤ valor b (x :: xs) * b := Nat.le_mul_of_pos_left b hv
        have hdiv : (valor b (x :: xs) * b + d) / b = valor b (x :: xs) := by
          rw [Nat.mul_comm, Nat.mul_add_div (by omega), Nat.div_eq_of_lt hd]; rfl
        have hmod : (valor b (x :: xs) * b + d) % b = d := by
          rw [Nat.mul_comm, Nat.mul_add_mod, Nat.mod_eq_of_lt hd]
        rw [digitos, dite_eq_right (by omega), hdiv, hmod,
          ih (x :: xs) (by simpa using hl)
            (fun y hy => hlt y (List.mem_append_left _ hy)) (.inr ⟨x, xs, rfl, hx⟩)]

/-- Los valores intermedios nunca pasan del final. Por eso, si el literal entero es menor que
2^53, todos los `double` del camino son enteros exactos. -/
theorem prefijo_le {b : Nat} (hb : 0 < b) (xs ys : List Nat) :
    valor b xs ≤ valor b (xs ++ ys) := by
  simp only [valor, List.foldl_append]
  generalize xs.foldl _ 0 = v
  induction ys generalizing v with
  | nil => exact Nat.le_refl _
  | cons y ys ih =>
    have := Nat.le_mul_of_pos_right v hb
    exact Nat.le_trans (by omega) (ih (v * b + y))

/-! ## Texto: `digit_char`, `digit_value` y la parte fraccionaria -/

def digitoChar (d : Nat) : Char :=
  if d < 10 then Char.ofNat ('0'.toNat + d) else Char.ofNat ('A'.toNat + d - 10)

def valorChar (c : Char) : Option Nat :=
  if c.isDigit then some (c.toNat - '0'.toNat)
  else
    let c := c.toLower
    if 'a' ≤ c ∧ c ≤ 'f' then some (c.toNat - 'a'.toNat + 10) else none

theorem valorChar_digitoChar : ∀ d < 16,
    valorChar (digitoChar d) = some d ∧ digitoChar d ≠ '.' ∧ digitoChar d ≠ '"' := by
  decide +kernel

/-- `parse_based_literal` tras el prefijo y la comilla. `(v, k)` representa `v / b^k`. -/
def leer (b : Nat) : List Char → Nat → Nat → Bool → Option (Nat × Nat)
  | [], v, k, _ => some (v, k)
  | c :: r, v, k, f =>
    if c = '"' then some (v, k)
    else if c = '.' then leer b r v k true
    else match valorChar c with
      | none => none
      | some d => if d < b then leer b r (v * b + d) (if f then k + 1 else k) f else none

/-- Cifras de `r/m`: como mucho `i`, y se detiene cuando no queda resto. -/
def fraccion (b m : Nat) : Nat → Nat → List Nat
  | 0, _ => []
  | i + 1, r => if r = 0 then [] else r * b / m :: fraccion b m i (r * b % m)

/-- `print_in_base` (sin el signo) para `w + r/m`, con `i` cifras tras el punto como mucho. `i`
es `FRACTION_DIGITS` (16) salvo en las bases 2, 4, 8 y 16, donde no hay límite: ahí basta con
que `i` sea grande, porque el bucle se detiene solo (`bucle_termina`). -/
def imprimir (i b w r m : Nat) : List Char :=
  (digitos b w).map digitoChar ++
    if r = 0 then [] else '.' :: (fraccion b m i r).map digitoChar

theorem leer_digitos {b : Nat} (hb : b ≤ 16) (s : List Char) :
    ∀ (ds : List Nat) (v k : Nat) (f : Bool), (∀ d ∈ ds, d < b) →
      leer b (ds.map digitoChar ++ s) v k f =
        leer b s (ds.foldl (fun v d => v * b + d) v) (if f then k + ds.length else k) f := by
  intro ds
  induction ds with
  | nil => intro v k f _; simp
  | cons d ds ih =>
    intro v k f h
    have hd : d < b := h d (by simp)
    obtain ⟨h1, h2, h3⟩ := valorChar_digitoChar d (by omega)
    simp only [List.map_cons, List.cons_append, leer, h1, h2, h3, ite_false, hd, ite_true]
    rw [ih _ _ _ (fun x hx => h x (List.mem_cons_of_mem _ hx))]
    cases f <;> simp [Nat.add_assoc, Nat.add_comm 1]

theorem fraccion_lt {b m : Nat} (hb : 0 < b) (hm : 0 < m) :
    ∀ i r, r < m → ∀ d ∈ fraccion b m i r, d < b := by
  intro i
  induction i with
  | zero => simp [fraccion]
  | succ i ih =>
    intro r hr d hd
    rw [fraccion] at hd
    split at hd
    · simp at hd
    · rcases List.mem_cons.mp hd with rfl | hd
      · apply Nat.div_lt_of_lt_mul
        exact Nat.mul_lt_mul_of_pos_right hr hb
      · exact ih _ (Nat.mod_lt _ hm) d hd

/-- Lo ya escrito más el resto pendiente es siempre el número original. -/
theorem fraccion_valor {b m : Nat} (hm : 0 < m) :
    ∀ i r v, r < m → ∃ r', r' < m ∧
      (fraccion b m i r).foldl (fun v d => v * b + d) v * m + r' =
        (v * m + r) * b ^ (fraccion b m i r).length ∧
      (r' = 0 ∨ (fraccion b m i r).length = i) := by
  intro i
  induction i with
  | zero => intro r v hr; exact ⟨r, hr, by simp [fraccion], .inr rfl⟩
  | succ i ih =>
    intro r v hr
    rw [fraccion]
    split
    · next h => exact ⟨0, hm, by simp [h], .inl rfl⟩
    · obtain ⟨r', h1, h2, h3⟩ := ih (r * b % m) (v * b + r * b / m) (Nat.mod_lt _ hm)
      refine ⟨r', h1, ?_, by simpa using h3⟩
      have e : (v * b + r * b / m) * m + r * b % m = (v * m + r) * b := by
        have := Nat.div_add_mod (r * b) m
        rw [Nat.add_mul, Nat.add_mul, Nat.add_assoc, Nat.mul_comm (r * b / m), this,
          Nat.mul_right_comm]
      simp only [List.foldl_cons, List.length_cons]
      rw [h2, e, Nat.pow_succ, Nat.mul_assoc, Nat.mul_comm b]

/-- Ida y vuelta completa. Al leer lo impreso se obtiene `num / b^k`, que es el número original
salvo un resto `r'/(m·b^k)`: cero, o menor que una unidad de la cifra `i`. -/
theorem ida_y_vuelta {i b w r m : Nat} (hb : 2 ≤ b) (hb' : b ≤ 16) (hr : r < m) :
    ∃ num k r', leer b (imprimir i b w r m ++ ['"']) 0 0 false = some (num, k) ∧
      num * m + r' = (w * m + r) * b ^ k ∧ r' < m ∧ k ≤ i ∧ (r' = 0 ∨ k = i) := by
  have hw : (digitos b w).foldl (fun v d => v * b + d) 0 = w := valor_digitos b w
  by_cases h0 : r = 0
  · refine ⟨w, 0, 0, ?_, by simp [h0], by omega, by omega, .inl rfl⟩
    rw [imprimir, ite_eq_left h0, List.append_nil, leer_digitos hb' _ _ _ _ _ (digitos_lt hb w), hw]
    simp [leer]
  · obtain ⟨r', h1, h2, h3⟩ := fraccion_valor (b := b) (by omega) i r w hr
    have hlen : ∀ i r, (fraccion b m i r).length ≤ i := by
      intro i
      induction i with
      | zero => simp [fraccion]
      | succ i ih =>
        intro r; rw [fraccion]; split
        · simp
        · simpa using ih _
    refine ⟨_, _, r', ?_, h2, h1, hlen i r, h3⟩
    rw [imprimir, ite_eq_right h0, List.append_assoc, leer_digitos hb' _ _ _ _ _ (digitos_lt hb w), hw]
    have hp : ('.' : Char) ≠ '"' := by decide
    simp only [List.cons_append, leer, hp, ite_false, ite_true]
    rw [leer_digitos hb' _ _ _ _ _ (fraccion_lt (by omega) (by omega) i r hr)]
    simp [leer]

/-- Los enteros vuelven exactos en todas las bases. -/
theorem entero_exacto {b : Nat} (hb : 2 ≤ b) (hb' : b ≤ 16) (i w : Nat) :
    leer b (imprimir i b w 0 1 ++ ['"']) 0 0 false = some (w, 0) := by
  rw [imprimir, ite_eq_left rfl, List.append_nil, leer_digitos hb' _ _ _ _ _ (digitos_lt hb w)]
  have hw : (digitos b w).foldl (fun v d => v * b + d) 0 = w := valor_digitos b w
  simp [leer, hw]

/-- El bucle termina: si `m` divide a `r * b^j`, tras `j` cifras no queda resto y permitir más
no cambia lo que se escribe. -/
theorem bucle_termina {b m : Nat} (hm : 0 < m) :
    ∀ j i r, r < m → m ∣ r * b ^ j → j ≤ i → fraccion b m i r = fraccion b m j r := by
  intro j
  induction j with
  | zero =>
    intro i r hr hd _
    have : r = 0 := Nat.eq_zero_of_dvd_of_lt (by simpa using hd) hr
    subst this
    cases i <;> simp [fraccion]
  | succ j ih =>
    intro i r hr hd hi
    obtain ⟨i, rfl⟩ : ∃ i', i = i' + 1 := ⟨i - 1, by omega⟩
    rw [fraccion, fraccion]
    split
    · rfl
    · rw [ih i _ (Nat.mod_lt _ hm) ?_ (by omega)]
      have e : r * b ^ (j + 1) = m * (r * b / m * b ^ j) + r * b % m * b ^ j := by
        rw [← Nat.mul_assoc, ← Nat.add_mul, Nat.div_add_mod, Nat.pow_succ, Nat.mul_comm (b ^ j),
          Nat.mul_assoc]
      rw [e] at hd
      exact (Nat.dvd_add_right (Nat.dvd_mul_right _ _)).mp hd

/-- La vuelta es exacta si el denominador divide a `b^i`. -/
theorem fraccion_exacta {i b w r m : Nat} (hb : 2 ≤ b) (hb' : b ≤ 16) (hr : r < m)
    (hm : m ∣ b ^ i) :
    ∃ num k, leer b (imprimir i b w r m ++ ['"']) 0 0 false = some (num, k) ∧
      num * m = (w * m + r) * b ^ k := by
  obtain ⟨num, k, r', h1, h2, h3, _, h5⟩ := ida_y_vuelta (i := i) (w := w) hb hb' hr
  refine ⟨num, k, h1, ?_⟩
  have : r' = 0 := by
    rcases h5 with h | rfl
    · exact h
    · have hd : m ∣ num * m + r' := h2 ▸ Nat.dvd_trans hm (Nat.dvd_mul_left _ _)
      have : m ∣ r' := (Nat.dvd_add_right (Nat.dvd_mul_left m num)).mp hd
      exact Nat.eq_zero_of_dvd_of_lt this h3
  omega

/-- En las bases 2, 4, 8 y 16, sin límite de cifras, toda fracción binaria `r / 2^j` (es decir,
todo `double`) se escribe entera en `j` cifras o menos, y al leerla vuelve exacta. -/
theorem potencia_de_dos_exacta {b : Nat} (hb : b ∈ [2, 4, 8, 16]) {i j w r : Nat}
    (hr : r < 2 ^ j) (hi : j ≤ i) :
    imprimir i b w r (2 ^ j) = imprimir j b w r (2 ^ j) ∧
      ∃ num k, leer b (imprimir i b w r (2 ^ j) ++ ['"']) 0 0 false = some (num, k) ∧
        num * 2 ^ j = (w * 2 ^ j + r) * b ^ k := by
  have h2 : 2 ∣ b ∧ 2 ≤ b ∧ b ≤ 16 := by
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hb
    omega
  have hd : ∀ i, j ≤ i → 2 ^ j ∣ b ^ i := fun i hi =>
    Nat.dvd_trans (Nat.pow_dvd_pow 2 hi) (by obtain ⟨c, hc⟩ := h2.1; rw [hc, Nat.mul_pow]; exact Nat.dvd_mul_right _ _)
  refine ⟨?_, fraccion_exacta h2.2.1 h2.2.2 hr (hd i hi)⟩
  rw [imprimir, imprimir, bucle_termina (Nat.pow_pos (by omega)) j i r hr
    (Nat.dvd_trans (hd j (Nat.le_refl _)) (Nat.dvd_mul_left _ _)) hi]

/-- En las demás bases el corte sí pierde información: 1/2 en base 3 es 0.111… sin fin, y
con 16 cifras se lee algo menor que 1/2. -/
theorem ternario_trunca :
    leer 3 (imprimir 16 3 0 1 2 ++ ['"']) 0 0 false = some (21523360, 16) ∧
      21523360 * 2 < 3 ^ 16 := by decide +kernel

end Bases
