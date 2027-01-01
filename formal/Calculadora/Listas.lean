/-!
# Listas compartidas

Modelo de `src/core/value.c` y de cómo guarda los valores `src/core/symbols.zig`. Una lista se
comparte contando referencias y solo se copia al cambiar un elemento. Se compara con una máquina
de valores puros, donde cada variable tiene su propia copia: `programa_ok` dice que no se pueden
distinguir y que la memoria se usa bien.

Los elementos son de un tipo cualquiera `α`: nada depende de cómo opera `double`.
-/
namespace Listas

/-- Un `Value`: un número o una referencia a una lista. -/
inductive Valor (α : Type) | num (x : α) | lista (p : Nat)

/-- Una `List`: `count` es `items.length`. -/
structure Celda (α : Type) where
  refs : Nat
  cap : Nat
  items : List α

/-- La memoria. Las direcciones liberadas no se reutilizan, así que todo acceso a una lista ya
liberada se detecta: las funciones devuelven `none`. -/
structure Monton (α : Type) where
  celda : Nat → Option (Celda α)
  sig : Nat

/-- Lo que ve quien usa la calculadora. -/
inductive Puro (α : Type) | num (x : α) | lista (xs : List α)

/-- Lo único que se necesita de `double`: NaN y qué números valen como índice. -/
structure Numeros (α : Type) where
  nan : α
  pos : α → Option Nat

variable {α : Type} (N : Numeros α)

/-! ## Las funciones de C

Devuelven `none` si tocan memoria liberada, liberan dos veces o escriben fuera del búfer. `hay`
dice si `malloc` tiene éxito. -/

def Monton.pon (h : Monton α) (p : Nat) (c : Option (Celda α)) : Monton α :=
  { h with celda := fun q => if q = p then c else h.celda q }

/-- `list_retain`. -/
def retiene (h : Monton α) : Valor α → Option (Monton α)
  | .num _ => some h
  | .lista p => match h.celda p with
    | none => none
    | some c => some (h.pon p (some { c with refs := c.refs + 1 }))

/-- `list_release`. -/
def suelta (h : Monton α) : Valor α → Option (Monton α)
  | .num _ => some h
  | .lista p => match h.celda p with
    | none => none
    | some c => some (h.pon p (if c.refs - 1 = 0 then none else some { c with refs := c.refs - 1 }))

/-- `list_new` y el relleno de sus elementos. -/
def nueva (h : Monton α) (items : List α) : Monton α × Valor α :=
  ({ (h.pon h.sig (some ⟨1, items.length, items⟩)) with sig := h.sig + 1 }, .lista h.sig)

/-- El resultado de una operación: la lista nueva, o NaN si no hay memoria. -/
def resultado (h : Monton α) (items : List α) (hay : Bool) : Monton α × Valor α :=
  if hay then nueva h items else (h, .num N.nan)

/-- `value_items`. -/
def elementos (h : Monton α) : Valor α → Option (List α)
  | .num x => some [x]
  | .lista p => (h.celda p).map (·.items)

/-- `value_map`. -/
def mapea (h : Monton α) (f : α → α) (v : Valor α) (hay : Bool) : Option (Monton α × Valor α) :=
  match v with
  | .num x => some (h, .num (f x))
  | .lista p => do
    let xs ← elementos h (.lista p)
    let r := resultado N h (xs.map f) hay
    let h ← suelta r.1 (.lista p)
    return (h, r.2)

/-- Los elementos del resultado de `value_operate`; `none` si las longitudes no coinciden. -/
def combina (f : α → α → α) : Puro α → Puro α → Option (List α)
  | .lista xs, .lista ys => if xs.length = ys.length then some (List.zipWith f xs ys) else none
  | .lista xs, .num y => some (xs.map (f · y))
  | .num x, .lista ys => some (ys.map (f x ·))
  | .num x, .num y => some [f x y]

/-- Lo que se lee al seguir la referencia. -/
def lee (h : Monton α) : Valor α → Option (Puro α)
  | .num x => some (.num x)
  | .lista p => (h.celda p).map (.lista ·.items)

/-- `value_operate`. -/
def opera (h : Monton α) (f : α → α → α) (a b : Valor α) (hay : Bool) :
    Option (Monton α × Valor α) :=
  match a, b with
  | .num x, .num y => some (h, .num (f x y))
  | a, b => do
    let x ← lee h a
    let y ← lee h b
    let r := match combina f x y with
      | some zs => resultado N h zs hay
      | none => (h, .num N.nan)
    let h ← suelta r.1 a
    let h ← suelta h b
    return (h, r.2)

/-- `take_item`: el número, o NaN (y se suelta) si es una lista. -/
def toma (h : Monton α) : Valor α → Option (Monton α × α)
  | .num x => some (h, x)
  | .lista p => (suelta h (.lista p)).map (·, N.nan)

/-- `value_pair`. -/
def pareja (h : Monton α) (a b : Valor α) (hay : Bool) : Option (Monton α × Valor α) := do
  let (h, x) ← toma N h a
  let (h, y) ← toma N h b
  return resultado N h [x, y] hay

/-- `value_append`. Exige que la lista no esté compartida; `realloc` la cambia de sitio. -/
def agrega (h : Monton α) (l v : Valor α) (hay : Bool) : Option (Monton α × Valor α) := do
  let (h, x) ← toma N h v
  match l with
  | .num z => return (h, .num z)
  | .lista p =>
    let c ← h.celda p
    if c.refs ≠ 1 then none
    else if c.items.length = c.cap then
      if hay then
        if c.items.length < c.cap * 2 then
          let h := h.pon p none
          return ({ (h.pon h.sig (some ⟨1, c.cap * 2, c.items ++ [x]⟩)) with sig := h.sig + 1 },
            .lista h.sig)
        else none
      else
        let h ← suelta h (.lista p)
        return (h, .num N.nan)
    else if c.items.length < c.cap then
      return (h.pon p (some { c with items := c.items ++ [x] }), .lista p)
    else none

/-- `find_item`. -/
def busca (i : Puro α) (n : Nat) : Option Nat :=
  match i with
  | .lista _ => none
  | .num y => (N.pos y).filter (· < n)

/-- `value_index`. -/
def indexa (h : Monton α) (v i : Valor α) : Option (Monton α × Valor α) := do
  let xs ← elementos h v
  let y ← lee h i
  let r := match busca N y xs.length with
    | some k => xs.getD k N.nan
    | none => N.nan
  let h ← suelta h v
  let h ← suelta h i
  return (h, .num r)

/-- `make_unique`; el segundo `Option` es la falta de memoria. -/
def haceUnica (h : Monton α) (p : Nat) (hay : Bool) : Option (Option (Monton α × Nat)) := do
  let c ← h.celda p
  if c.refs = 1 then return some (h, p)
  else if hay then
    let r := nueva h c.items
    let h' ← suelta r.1 (.lista p)
    return some (h', h.sig)
  else return none

/-- `value_set_item` sobre la variable `v`: la memoria, la variable y el valor nuevo del
elemento. `g` combina el anterior con el asignado (en `=`, se queda con el asignado). -/
def ponItem (h : Monton α) (v i : Valor α) (g : α → α → α) (x : Valor α) (hay : Bool) :
    Option (Monton α × Valor α × Valor α) := do
  let xs ← elementos h v
  let y ← lee h i
  let r ← match busca N y xs.length, x with
    | some k, .num x => match v with
      | .num z => some (h, .num (g z x), .num (g z x))
      | .lista p => do
        match ← haceUnica h p hay with
        | none => some (h, v, .num N.nan)
        | some (h, p) =>
          let c ← h.celda p
          if c.refs ≠ 1 then none -- escribir en una lista compartida cambiaría otra variable
          else
            let n := g (c.items.getD k N.nan) x
            some (h.pon p (some { c with items := c.items.set k n }), .lista p, .num n)
    | _, _ => some (h, v, .num N.nan)
  let h ← suelta r.1 i
  let h ← suelta h x
  return (h, r.2)

/-! ## Las mismas operaciones con valores puros -/

namespace Puro

def elementos : Puro α → List α
  | .num x => [x]
  | .lista xs => xs

def creada (xs : List α) (hay : Bool) : Puro α := if hay then .lista xs else .num N.nan

def mapea (f : α → α) (hay : Bool) : Puro α → Puro α
  | .num x => .num (f x)
  | .lista xs => creada N (xs.map f) hay

def opera (f : α → α → α) (hay : Bool) : Puro α → Puro α → Puro α
  | .num x, .num y => .num (f x y)
  | a, b => match combina f a b with
    | some zs => creada N zs hay
    | none => .num N.nan

/-- Un elemento de una lista: las listas no se anidan. -/
def numero : Puro α → α
  | .num x => x
  | .lista _ => N.nan

def indexa (v i : Puro α) : Puro α :=
  .num (match busca N i v.elementos.length with
    | some k => v.elementos.getD k N.nan
    | none => N.nan)

end Puro

/-! ## El invariante: cada contador es exacto -/

def apunta (p : Nat) : Valor α → Bool
  | .num _ => false
  | .lista q => q == p

/-- Cuántos dueños tiene la lista `p`. -/
def cuantos (p : Nat) (D : List (Valor α)) : Nat := D.countP (apunta p)

/-- `D` son todos los dueños de referencias: variables, `ans` y pila del analizador. -/
structure Cuenta (h : Monton α) (D : List (Valor α)) : Prop where
  /-- El contador es el número de dueños y nunca es 0: no hay fugas. Los elementos caben, y
  ninguna lista tiene uno solo (sería un número). -/
  vivas : ∀ p c, h.celda p = some c →
    c.refs = cuantos p D ∧ 0 < c.refs ∧ c.items.length ≤ c.cap ∧ c.items.length ≠ 1
  /-- Nadie apunta a una lista liberada. -/
  libres : ∀ p, h.celda p = none → cuantos p D = 0
  nuevas : ∀ p, h.sig ≤ p → h.celda p = none

/-- El valor que representa una referencia. -/
def abs (h : Monton α) (v : Valor α) : Puro α := (lee h v).getD (.num N.nan)

variable {N} {h : Monton α} {D : List (Valor α)}

@[simp] theorem abs_num (x : α) : abs N h (.num x) = .num x := rfl

@[simp] theorem cuantos_num (p : Nat) (x : α) : cuantos p (.num x :: D) = cuantos p D := by
  simp [cuantos, apunta]

@[simp] theorem cuantos_lista (p q : Nat) :
    cuantos p ((.lista q : Valor α) :: D) = cuantos p D + if q = p then 1 else 0 := by
  simp [cuantos, apunta, List.countP_cons]

theorem Cuenta.perm {D' : List (Valor α)} (hc : Cuenta h D) (hp : D.Perm D') : Cuenta h D' := by
  have e : ∀ p, cuantos p D' = cuantos p D := fun p => (hp.countP_eq _).symm
  exact ⟨fun p c h => by rw [e]; exact hc.vivas p c h, fun p h => by rw [e]; exact hc.libres p h,
    hc.nuevas⟩

theorem no_apunta {p q : Nat} (h0 : cuantos p D = 0) (hq : (.lista q : Valor α) ∈ D) : q ≠ p := by
  intro e; subst e
  have := List.countP_eq_zero.mp h0 _ hq
  simp [apunta] at this

theorem Cuenta.viva {p : Nat} (hc : Cuenta h D) (hp : (.lista p : Valor α) ∈ D) :
    ∃ c, h.celda p = some c := by
  cases e : h.celda p with
  | some c => exact ⟨c, rfl⟩
  | none => exact absurd rfl (no_apunta (hc.libres p e) hp)

theorem Cuenta.num {x : α} : Cuenta h (.num x :: D) ↔ Cuenta h D :=
  ⟨fun c => ⟨by simpa using c.vivas, by simpa using c.libres, c.nuevas⟩,
   fun c => ⟨by simpa using c.vivas, by simpa using c.libres, c.nuevas⟩⟩

theorem lee_abs (hc : Cuenta h D) {v : Valor α} (hv : v ∈ D) : lee h v = some (abs N h v) := by
  cases v with
  | num x => rfl
  | lista p => obtain ⟨c, e⟩ := hc.viva hv; simp [abs, lee, e]

theorem elementos_abs (hc : Cuenta h D) {v : Valor α} (hv : v ∈ D) :
    elementos h v = some (abs N h v).elementos := by
  cases v with
  | num x => rfl
  | lista p => obtain ⟨c, e⟩ := hc.viva hv; simp [abs, lee, elementos, e, Puro.elementos]

/-- Ningún otro dueño nota el cambio de `h` a `h'`. -/
def Igual (N : Numeros α) (h h' : Monton α) (D : List (Valor α)) : Prop :=
  ∀ d ∈ D, abs N h' d = abs N h d

theorem Igual.refl : Igual N h h D := fun _ _ => rfl

theorem Igual.trans {h' h'' : Monton α} (a : Igual N h h' D) (b : Igual N h' h'' D) :
    Igual N h h'' D := fun d hd => (b d hd).trans (a d hd)

theorem Igual.cola {h' : Monton α} {v : Valor α} (a : Igual N h h' (v :: D)) : Igual N h h' D :=
  fun d hd => a d (List.mem_cons_of_mem _ hd)

theorem Igual.map {h' : Monton α} (a : Igual N h h' D) : D.map (abs N h') = D.map (abs N h) :=
  List.map_congr_left a

theorem retiene_ok {v : Valor α} (hc : Cuenta h D) (hv : v ∈ D) :
    ∃ h', retiene h v = some h' ∧ Cuenta h' (v :: D) ∧ Igual N h h' (v :: D) := by
  cases v with
  | num x => exact ⟨h, rfl, Cuenta.num.mpr hc, .refl⟩
  | lista p =>
    obtain ⟨c, e⟩ := hc.viva hv
    refine ⟨_, by simp only [retiene, e]; rfl, ⟨?_, ?_, ?_⟩, ?_⟩
    · intro q c' hq
      simp only [Monton.pon] at hq
      split at hq
      · next hqp =>
        subst hqp; simp at hq; subst hq
        have := hc.vivas q c e
        simp; omega
      · next hqp => simpa [Ne.symm hqp] using hc.vivas q c' hq
    · intro q hq
      simp only [Monton.pon] at hq
      split at hq
      · simp at hq
      · next hqp => simpa [Ne.symm hqp] using hc.libres q hq
    · intro q hq
      have := hc.nuevas q hq
      simp only [Monton.pon]
      split
      · next hqp => subst hqp; simp [e] at this
      · exact this
    · intro d _
      cases d with
      | num x => rfl
      | lista q =>
        by_cases hqp : q = p
        · subst hqp; simp [abs, lee, Monton.pon, e]
        · simp [abs, lee, Monton.pon, hqp]

theorem suelta_ok {v : Valor α} (hc : Cuenta h (v :: D)) :
    ∃ h', suelta h v = some h' ∧ Cuenta h' D ∧ Igual N h h' D := by
  cases v with
  | num x => exact ⟨h, rfl, Cuenta.num.mp hc, .refl⟩
  | lista p =>
    obtain ⟨c, e⟩ := hc.viva (p := p) (by simp)
    have hp := hc.vivas p c e
    simp at hp
    refine ⟨_, by simp only [suelta, e]; rfl, ⟨?_, ?_, ?_⟩, ?_⟩
    · intro q c' hq
      simp only [Monton.pon] at hq
      split at hq
      · next hqp =>
        subst hqp
        split at hq
        · simp at hq
        · simp at hq; subst hq; dsimp only; omega
      · next hqp => simpa [Ne.symm hqp] using hc.vivas q c' hq
    · intro q hq
      simp only [Monton.pon] at hq
      split at hq
      · next hqp =>
        subst hqp
        split at hq
        · omega
        · simp at hq
      · next hqp => simpa [Ne.symm hqp] using hc.libres q hq
    · intro q hq
      have := hc.nuevas q hq
      simp only [Monton.pon]
      split
      · next hqp => subst hqp; simp [e] at this
      · exact this
    · intro d hd
      cases d with
      | num x => rfl
      | lista q =>
        by_cases hqp : q = p
        · subst hqp
          have : cuantos q D ≠ 0 := fun h0 => no_apunta h0 hd rfl
          have h1 : ¬ c.refs - 1 = 0 := by omega
          simp [abs, lee, Monton.pon, e, h1]
        · simp [abs, lee, Monton.pon, hqp]

/-- Una celda recién reservada, con sitio de sobra o no. -/
theorem reserva_ok {items : List α} {cap : Nat} (hc : Cuenta h D) (h1 : items.length ≠ 1)
    (hcap : items.length ≤ cap) :
    let h' : Monton α := { (h.pon h.sig (some ⟨1, cap, items⟩)) with sig := h.sig + 1 }
    Cuenta h' (.lista h.sig :: D) ∧ Igual N h h' D ∧ abs N h' (.lista h.sig) = .lista items := by
  have h0 : h.celda h.sig = none := hc.nuevas _ (Nat.le_refl _)
  have hz := hc.libres _ h0
  refine ⟨⟨?_, ?_, ?_⟩, ?_, by simp [abs, lee, Monton.pon]⟩
  · intro q c hq
    simp only [Monton.pon] at hq
    split at hq
    · next hqp => subst hqp; simp at hq; subst hq; simp [hz, h1, hcap]
    · next hqp => simpa [Ne.symm hqp] using hc.vivas q c hq
  · intro q hq
    simp only [Monton.pon] at hq
    split at hq
    · simp at hq
    · next hqp => simpa [Ne.symm hqp] using hc.libres q hq
  · intro q hq
    dsimp only at hq
    simp only [Monton.pon]
    rw [ite_eq_right (by omega)]
    exact hc.nuevas q (by omega)
  · intro d hd
    cases d with
    | num x => rfl
    | lista q => simp [abs, lee, Monton.pon, no_apunta hz hd]

theorem nueva_ok {items : List α} (hc : Cuenta h D) (h1 : items.length ≠ 1) :
    Cuenta (nueva h items).1 ((nueva h items).2 :: D) ∧ Igual N h (nueva h items).1 D ∧
      abs N (nueva h items).1 (nueva h items).2 = .lista items :=
  reserva_ok hc h1 (Nat.le_refl _)

theorem resultado_ok {items : List α} (hc : Cuenta h D) (h1 : items.length ≠ 1) (hay : Bool) :
    Cuenta (resultado N h items hay).1 ((resultado N h items hay).2 :: D) ∧
      Igual N h (resultado N h items hay).1 D ∧
      abs N (resultado N h items hay).1 (resultado N h items hay).2 = Puro.creada N items hay := by
  cases hay with
  | false => exact ⟨Cuenta.num.mpr hc, .refl, rfl⟩
  | true => exact nueva_ok hc h1

/-- Una lista con dueño no tiene un solo elemento. -/
theorem no_uno {p : Nat} {xs : List α} (hc : Cuenta h D) (hp : (.lista p : Valor α) ∈ D)
    (e : abs N h (.lista p) = .lista xs) : xs.length ≠ 1 := by
  obtain ⟨c, hcel⟩ := hc.viva hp
  simp [abs, lee, hcel] at e
  subst e
  exact (hc.vivas p c hcel).2.2.2

/-! ## Cada función

Consume las referencias que recibe, entrega la del resultado y nadie más (`D`) nota nada. -/

theorem suelta_bajo {r v : Valor α} (hc : Cuenta h (r :: v :: D)) :
    ∃ h', suelta h v = some h' ∧ Cuenta h' (r :: D) ∧ Igual N h h' (r :: D) :=
  suelta_ok (hc.perm (.swap _ _ _))

theorem mapea_ok {v : Valor α} (hc : Cuenta h (v :: D)) (f : α → α) (hay : Bool) :
    ∃ h' r, mapea N h f v hay = some (h', r) ∧ Cuenta h' (r :: D) ∧ Igual N h h' D ∧
      abs N h' r = (abs N h v).mapea N f hay := by
  cases v with
  | num x => exact ⟨h, _, rfl, Cuenta.num.mpr (Cuenta.num.mp hc), .refl, rfl⟩
  | lista p =>
    obtain ⟨c, e⟩ := hc.viva (p := p) (by simp)
    have ha : abs N h (.lista p) = .lista c.items := by simp [abs, lee, e]
    have hr := resultado_ok (N := N) (items := c.items.map f) hc
      (by simpa using no_uno hc (by simp) ha) hay
    obtain ⟨h', e', hc', hi⟩ := suelta_bajo (N := N) hr.1
    refine ⟨h', _, by simp [mapea, elementos, e, e'], hc', hr.2.1.cola.trans hi.cola, ?_⟩
    rw [hi _ (by simp), hr.2.2, ha]; rfl

theorem combina_no_uno {f : α → α → α} {a b : Valor α} {zs : List α} (hc : Cuenta h D)
    (ha : a ∈ D) (hb : b ∈ D) (hl : ∀ x y, ¬ (a = .num x ∧ b = .num y))
    (hz : combina f (abs N h a) (abs N h b) = some zs) : zs.length ≠ 1 := by
  cases a with
  | num x => cases b with
    | num y => exact absurd ⟨rfl, rfl⟩ (hl x y)
    | lista q =>
      obtain ⟨c, e⟩ := hc.viva hb
      have h1 := (hc.vivas q c e).2.2.2
      simp [abs, lee, e, combina] at hz; subst hz; simpa using h1
  | lista p =>
    obtain ⟨c, e⟩ := hc.viva ha
    have h1 := (hc.vivas p c e).2.2.2
    cases b with
    | num y => simp [abs, lee, e, combina] at hz; subst hz; simpa using h1
    | lista q =>
      obtain ⟨c', e'⟩ := hc.viva hb
      simp [abs, lee, e, e', combina] at hz
      obtain ⟨hlen, rfl⟩ := hz
      simp; omega

theorem opera_ok {a b : Valor α} (hc : Cuenta h (a :: b :: D)) (f : α → α → α) (hay : Bool) :
    ∃ h' r, opera N h f a b hay = some (h', r) ∧ Cuenta h' (r :: D) ∧ Igual N h h' D ∧
      abs N h' r = Puro.opera N f hay (abs N h a) (abs N h b) := by
  by_cases hn : ∃ x y, a = .num x ∧ b = .num y
  · obtain ⟨x, y, rfl, rfl⟩ := hn
    exact ⟨h, _, rfl, Cuenta.num.mpr (Cuenta.num.mp (Cuenta.num.mp hc)), .refl, rfl⟩
  · have hla := lee_abs (N := N) hc (v := a) (by simp)
    have hlb := lee_abs (N := N) hc (v := b) (by simp)
    have e1 : opera N h f a b hay = (do
        let x ← lee h a
        let y ← lee h b
        let r := match combina f x y with
          | some zs => resultado N h zs hay
          | none => (h, .num N.nan)
        let h ← suelta r.1 a
        let h ← suelta h b
        return (h, r.2)) := by
      cases a <;> cases b <;> first | rfl | exact absurd ⟨_, _, rfl, rfl⟩ hn
    have e2 : Puro.opera N f hay (abs N h a) (abs N h b) =
        match combina f (abs N h a) (abs N h b) with
        | some zs => Puro.creada N zs hay
        | none => .num N.nan := by
      cases a <;> cases b
      · exact absurd ⟨_, _, rfl, rfl⟩ hn
      all_goals
        simp only [abs] at *
        try obtain ⟨c, e⟩ := hc.viva (p := _) (List.mem_cons_self ..)
        try obtain ⟨c', e'⟩ := hc.viva (p := _) (List.mem_cons_of_mem _ (List.mem_cons_self ..))
        simp [lee, *, Puro.opera]
    have hr : ∃ r : Monton α × Valor α, (match combina f (abs N h a) (abs N h b) with
          | some zs => resultado N h zs hay
          | none => (h, .num N.nan)) = r ∧ Cuenta r.1 (r.2 :: a :: b :: D) ∧
          Igual N h r.1 (a :: b :: D) ∧
          abs N r.1 r.2 = Puro.opera N f hay (abs N h a) (abs N h b) := by
      refine ⟨_, rfl, ?_⟩
      rw [e2]
      cases hz : combina f (abs N h a) (abs N h b) with
      | none => exact ⟨Cuenta.num.mpr hc, .refl, rfl⟩
      | some zs =>
        exact resultado_ok hc (combina_no_uno hc (by simp) (by simp)
          (fun x y hxy => hn ⟨x, y, hxy⟩) hz) hay
    obtain ⟨r, er, hc1, hi1, ha1⟩ := hr
    obtain ⟨h2, es, hc2, hi2⟩ := suelta_bajo (N := N) hc1
    obtain ⟨h3, es', hc3, hi3⟩ := suelta_bajo (N := N) hc2
    refine ⟨h3, r.2, ?_, hc3, hi1.cola.cola.trans (hi2.cola.cola.trans hi3.cola), ?_⟩
    · rw [e1]; simp [hla, hlb, er, es, es']
    · rw [hi3 _ (by simp), hi2 _ (by simp), ha1]

theorem toma_ok {v : Valor α} (hc : Cuenta h (v :: D)) :
    ∃ h', toma N h v = some (h', (abs N h v).numero N) ∧ Cuenta h' D ∧ Igual N h h' D := by
  cases v with
  | num x => exact ⟨h, rfl, Cuenta.num.mp hc, .refl⟩
  | lista p =>
    obtain ⟨c, e⟩ := hc.viva (p := p) (by simp)
    obtain ⟨h', e', r⟩ := suelta_ok (N := N) hc
    exact ⟨h', by simp [toma, e', abs, lee, e, Puro.numero], r⟩

theorem pareja_ok {a b : Valor α} (hc : Cuenta h (a :: b :: D)) (hay : Bool) :
    ∃ h' r, pareja N h a b hay = some (h', r) ∧ Cuenta h' (r :: D) ∧ Igual N h h' D ∧
      abs N h' r = Puro.creada N [(abs N h a).numero N, (abs N h b).numero N] hay ∧
      ∀ p, r = .lista p → cuantos p D = 0 := by
  obtain ⟨h1, e1, hc1, hi1⟩ := toma_ok (N := N) hc
  obtain ⟨h2, e2, hc2, hi2⟩ := toma_ok (N := N) hc1
  rw [hi1 _ (by simp)] at e2
  have hr := resultado_ok (N := N) (items := [(abs N h a).numero N, (abs N h b).numero N]) hc2
    (by simp) hay
  refine ⟨(resultado N h2 [(abs N h a).numero N, (abs N h b).numero N] hay).1,
    (resultado N h2 [(abs N h a).numero N, (abs N h b).numero N] hay).2,
    by simp [pareja, e1, e2], hr.1, hi1.cola.trans (hi2.trans hr.2.1), hr.2.2,
    fun p hp => ?_⟩
  cases hay with
  | false => simp [resultado] at hp
  | true =>
    simp [resultado, nueva] at hp; subst hp
    exact hc2.libres _ (hc2.nuevas _ (Nat.le_refl _))

/-- Añadir a una lista con un solo dueño y dos elementos o más. Si falta memoria, NaN. -/
theorem agrega_ok {p : Nat} {v : Valor α} {xs : List α} (hc : Cuenta h (.lista p :: v :: D))
    (h0 : cuantos p (v :: D) = 0) (hx : abs N h (.lista p) = .lista xs) (h2 : 2 ≤ xs.length)
    (hay : Bool) :
    ∃ h' r, agrega N h (.lista p) v hay = some (h', r) ∧ Cuenta h' (r :: D) ∧ Igual N h h' D ∧
      ((∃ q, r = .lista q ∧ cuantos q D = 0 ∧
          abs N h' r = .lista (xs ++ [(abs N h v).numero N])) ∨
        (hay = false ∧ r = .num N.nan)) := by
  obtain ⟨h1, e1, hc1, hi1⟩ := toma_ok (N := N) (hc.perm (.swap _ _ _))
  have hD : cuantos p D = 0 := by
    cases v with
    | num x => simpa using h0
    | lista q => simp at h0; exact h0.1
  obtain ⟨c, e⟩ := hc1.viva (p := p) (by simp)
  have hx1 := hi1 (.lista p) (by simp)
  rw [hx] at hx1
  have hxs : c.items = xs := by simpa [abs, lee, e] using hx1
  subst hxs
  have hv := hc1.vivas p c e
  simp [hD] at hv
  by_cases hfull : c.items.length = c.cap
  · cases hay with
    | false =>
      obtain ⟨h3, e3, hc3, hi3⟩ := suelta_ok (N := N) hc1
      exact ⟨h3, .num N.nan, by simp [agrega, e1, e, hv.1, hfull, e3], Cuenta.num.mpr hc3,
        hi1.cola.trans hi3, .inr ⟨rfl, rfl⟩⟩
    | true =>
      -- La lista vieja se libera y la nueva ocupa otra dirección.
      have hs : suelta h1 (.lista p) = some (h1.pon p none) := by simp [suelta, e, hv.1]
      obtain ⟨h3, e3, hc3, hi3⟩ := suelta_ok (N := N) hc1
      rw [hs] at e3; simp at e3; subst e3
      have hr := reserva_ok (N := N) (items := c.items ++ [(abs N h v).numero N])
        (cap := c.cap * 2) hc3 (by rw [List.length_append, List.length_singleton]; omega)
        (by rw [List.length_append, List.length_singleton]; omega)
      have hlt : c.cap < c.cap * 2 := by omega
      refine ⟨_, .lista h1.sig, ?_, hr.1, hi1.cola.trans (hi3.trans hr.2.1),
        .inl ⟨_, rfl, hc3.libres _ (hc3.nuevas _ (Nat.le_refl _)), ?_⟩⟩
      · simp [agrega, e1, e, hv.1, hfull, hlt]; rfl
      · exact hr.2.2
  · have hlt : c.items.length < c.cap := by omega
    refine ⟨_, .lista p, by simp [agrega, e1, e, hv.1, hfull, hlt]; rfl, ⟨?_, ?_, ?_⟩,
      hi1.cola.trans ?_, .inl ⟨p, rfl, hD, by simp [abs, lee, Monton.pon]⟩⟩
    · intro q c' hq
      simp only [Monton.pon] at hq
      split at hq
      · next hqp =>
        subst hqp; simp at hq; subst hq
        refine ⟨by simp [hD], by simp, ?_, ?_⟩ <;>
          simp only [List.length_append, List.length_singleton] <;> omega
      · exact hc1.vivas q c' hq
    · intro q hq
      simp only [Monton.pon] at hq
      split at hq
      · simp at hq
      · exact hc1.libres q hq
    · intro q hq
      have := hc1.nuevas q hq
      simp only [Monton.pon]
      split
      · next hqp => subst hqp; simp [e] at this
      · exact this
    · intro d hd
      cases d with
      | num x => rfl
      | lista q => simp [abs, lee, Monton.pon, no_apunta hD hd]

theorem indexa_ok {v i : Valor α} (hc : Cuenta h (v :: i :: D)) :
    ∃ h' r, indexa N h v i = some (h', r) ∧ Cuenta h' (r :: D) ∧ Igual N h h' D ∧
      abs N h' r = Puro.indexa N (abs N h v) (abs N h i) := by
  obtain ⟨h1, e1, hc1, hi1⟩ := suelta_ok (N := N) hc
  obtain ⟨h2, e2, hc2, hi2⟩ := suelta_ok (N := N) hc1
  exact ⟨h2, _, by
      simp [indexa, elementos_abs (N := N) hc (v := v) (by simp),
        lee_abs (N := N) hc (v := i) (by simp), e1, e2],
    Cuenta.num.mpr hc2, hi1.cola.trans hi2, rfl⟩

/-- `v[i] = x` con valores puros: la variable y el valor de la expresión. -/
def Puro.ponItem (N : Numeros α) (v i : Puro α) (g : α → α → α) (x : Puro α) (copiada : Bool) :
    Puro α × Puro α :=
  match busca N i v.elementos.length, x with
  | some k, .num x => match v with
    | .num z => (.num (g z x), .num (g z x))
    | .lista xs =>
      if copiada then (.lista (xs.set k (g (xs.getD k N.nan) x)), .num (g (xs.getD k N.nan) x))
      else (v, .num N.nan)
  | _, _ => (v, .num N.nan)

theorem haceUnica_ok {p : Nat} (hc : Cuenta h (.lista p :: D)) :
    ∃ h' p', haceUnica h p true = some (some (h', p')) ∧ Cuenta h' (.lista p' :: D) ∧
      cuantos p' D = 0 ∧ Igual N h h' D ∧ abs N h' (.lista p') = abs N h (.lista p) := by
  obtain ⟨c, e⟩ := hc.viva (p := p) (by simp)
  have hv := hc.vivas p c e
  simp at hv
  by_cases h1 : c.refs = 1
  · exact ⟨h, p, by simp [haceUnica, e, h1], hc, by omega, .refl, rfl⟩
  · have ha : abs N h (.lista p) = .lista c.items := by simp [abs, lee, e]
    have hr := nueva_ok (N := N) (items := c.items) hc hv.2.2.2
    obtain ⟨h2, e2, hc2, hi2⟩ := suelta_bajo (N := N) hr.1
    refine ⟨h2, h.sig, by simp [haceUnica, e, h1, e2], hc2, ?_, hr.2.1.cola.trans hi2.cola, ?_⟩
    · have := hc.libres _ (hc.nuevas _ (Nat.le_refl _))
      simp at this; exact this.1
    · rw [hi2 _ (by simp [nueva]), ha]; exact hr.2.2

/-- Asignar un elemento cambia esa variable y ninguna otra, aunque compartieran la lista. La
falta de memoria solo se nota si había que copiar; entonces no cambia nada. -/
theorem ponItem_ok {v i x : Valor α} (hc : Cuenta h (v :: i :: x :: D)) (g : α → α → α)
    (hay : Bool) :
    ∃ h' v' r copiada, ponItem N h v i g x hay = some (h', v', r) ∧ Cuenta h' (v' :: r :: D) ∧
      Igual N h h' D ∧ (hay = true → copiada = true) ∧
      (abs N h' v', abs N h' r) = Puro.ponItem N (abs N h v) (abs N h i) g (abs N h x) copiada := by
  have hel := elementos_abs (N := N) hc (v := v) (by simp)
  have hli := lee_abs (N := N) hc (v := i) (by simp)
  -- Basta con saber qué pasa antes de soltar el índice y el valor.
  have fin : ∀ (h1 : Monton α) (v' : Valor α) (r : α), Cuenta h1 (v' :: i :: x :: D) →
      Igual N h h1 (i :: x :: D) →
      ∃ h', (do let h ← suelta h1 i; let h ← suelta h x; return (h, v', Valor.num r)) =
          some (h', v', .num r) ∧ Cuenta h' (v' :: .num r :: D) ∧ Igual N h h' D ∧
        abs N h' v' = abs N h1 v' := by
    intro h1 v' r hc1 hi1
    obtain ⟨h2, e2, hc2, hi2⟩ := suelta_bajo (N := N) hc1
    obtain ⟨h3, e3, hc3, hi3⟩ := suelta_bajo (N := N) hc2
    exact ⟨h3, by simp [e2, e3], (Cuenta.num.mpr hc3).perm (.swap _ _ _),
      hi1.cola.cola.trans (hi2.cola.cola.trans hi3.cola),
      by rw [hi3 _ (by simp), hi2 _ (by simp)]⟩
  have falla : ponItem N h v i g x hay =
        (do let h ← suelta h i; let h ← suelta h x; return (h, v, Valor.num N.nan)) →
      (∃ copiada, (hay = true → copiada = true) ∧
        (abs N h v, .num N.nan) =
          Puro.ponItem N (abs N h v) (abs N h i) g (abs N h x) copiada) →
      ∃ h' v' r copiada, ponItem N h v i g x hay = some (h', v', r) ∧
        Cuenta h' (v' :: r :: D) ∧ Igual N h h' D ∧ (hay = true → copiada = true) ∧
        (abs N h' v', abs N h' r) =
          Puro.ponItem N (abs N h v) (abs N h i) g (abs N h x) copiada := by
    intro e ⟨cop, hcop, hp⟩
    obtain ⟨h', e', hc', hi', ha'⟩ := fin h v N.nan hc .refl
    exact ⟨h', v, _, cop, e.trans e', hc', hi', hcop, by rw [ha']; exact hp⟩
  cases hk : busca N (abs N h i) (abs N h v).elementos.length with
  | none =>
    exact falla (by simp [ponItem, hel, hli, hk]) ⟨true, fun _ => rfl, by simp [Puro.ponItem, hk]⟩
  | some k =>
    cases x with
    | lista q =>
      obtain ⟨c, e⟩ := hc.viva (p := q) (by simp)
      exact falla (by simp [ponItem, hel, hli, hk])
        ⟨true, fun _ => rfl, by simp [Puro.ponItem, hk, abs, lee, e]⟩
    | num x =>
      cases v with
      | num z =>
        rw [abs_num] at hk
        obtain ⟨h', e', hc', hi', ha'⟩ := fin h (.num (g z x)) (g z x)
          (Cuenta.num.mpr (Cuenta.num.mp hc)) .refl
        refine ⟨h', _, _, true, ?_, hc', hi', fun _ => rfl, ?_⟩
        · rw [← e']; simp [ponItem, hel, hli, hk]
        · simp [Puro.ponItem, hk]
      | lista p =>
        obtain ⟨c, e⟩ := hc.viva (p := p) (by simp)
        have ha : abs N h (.lista p) = .lista c.items := by simp [abs, lee, e]
        by_cases hcopia : c.refs = 1 ∨ hay = true
        · have hu : ∃ h1 p1, haceUnica h p hay = some (some (h1, p1)) ∧
              Cuenta h1 (.lista p1 :: i :: .num x :: D) ∧ cuantos p1 (i :: .num x :: D) = 0 ∧
              Igual N h h1 (i :: .num x :: D) ∧
              abs N h1 (.lista p1) = abs N h (.lista p) := by
            rcases hcopia with h1 | h1
            · obtain ⟨h1', p1, e1, r⟩ := haceUnica_ok (N := N) hc
              have : haceUnica h p hay = haceUnica h p true := by simp [haceUnica, e, h1]
              exact ⟨h1', p1, this.trans e1, r⟩
            · subst h1; exact haceUnica_ok hc
          obtain ⟨h1, p1, e1, hc1, hz, hi1, ha1⟩ := hu
          obtain ⟨c1, ec1⟩ := hc1.viva (p := p1) (by simp)
          have hv1 := hc1.vivas p1 c1 ec1
          simp only [cuantos_lista, hz, ite_true] at hv1
          have hr1 : c1.refs = 1 := by omega
          have hit : c1.items = c.items := by
            rw [ha] at ha1; simpa [abs, lee, ec1] using ha1
          let n := g (c1.items.getD k N.nan) x
          have hc2 : Cuenta (h1.pon p1 (some { c1 with items := c1.items.set k n }))
              (.lista p1 :: i :: .num x :: D) := by
            refine ⟨?_, ?_, ?_⟩
            · intro q c' hq
              simp only [Monton.pon] at hq
              split at hq
              · next hqp =>
                subst hqp; simp at hq; subst hq
                simp only [cuantos_lista, hz, ite_true, List.length_set]; exact hv1
              · exact hc1.vivas q c' hq
            · intro q hq
              simp only [Monton.pon] at hq
              split at hq
              · simp at hq
              · exact hc1.libres q hq
            · intro q hq
              have := hc1.nuevas q hq
              simp only [Monton.pon]
              split
              · next hqp => subst hqp; simp [ec1] at this
              · exact this
          have hi2 : Igual N h1 (h1.pon p1 (some { c1 with items := c1.items.set k n }))
              (i :: .num x :: D) := by
            intro d hd
            cases d with
            | num x => rfl
            | lista q => simp [abs, lee, Monton.pon, no_apunta hz hd]
          obtain ⟨h', e', hc', hi', ha'⟩ := fin _ (.lista p1) n hc2 (hi1.trans hi2)
          refine ⟨h', _, _, true, ?_, hc', hi', fun _ => rfl, ?_⟩
          · rw [← e']
            simp [ponItem, hel, hli, hk, e1, ec1, hr1, n]
          · have hn : abs N (h1.pon p1 (some { c1 with items := c1.items.set k n })) (.lista p1) =
                .lista (c1.items.set k n) := by simp [abs, lee, Monton.pon]
            rw [ha', hn]
            rw [ha] at hk ⊢
            simp [Puro.ponItem, hk, n, hit]
        · have hr : ¬ c.refs = 1 := fun h => hcopia (.inl h)
          have hh : hay = false := by cases hay <;> simp_all
          subst hh
          refine falla (by simp [ponItem, hel, hli, hk, haceUnica, e, hr]) ⟨false, by simp, ?_⟩
          rw [ha] at hk ⊢
          simp [Puro.ponItem, hk]

/-! ## Programas enteros

El analizador evalúa sobre una pila y las variables (globales, `ans` y locales, que se abren y
cierran en orden) se guardan aparte. -/

inductive Instr (α : Type)
  | num (x : α)
  /-- Leer la variable `i` (`symbol_get`). -/
  | lee (i : Nat)
  /-- `i = ...`: guarda otra referencia y suelta el valor anterior (`Value.store`). -/
  | guarda (i : Nat)
  /-- Descartar el resultado, o el que está debajo (`choose`, `StatementList`). -/
  | quita | quitaBajo
  /-- `[]` y `[a, b, ...]` con los `n` últimos valores. -/
  | vacia | lista (n : Nat)
  | mapea (f : α → α)
  | opera (f : α → α → α)
  /-- `v[i]`, con `i` encima de `v`. -/
  | indexa
  /-- `v[i] op= x`, con `x` encima de `i`. -/
  | ponItem (v : Nat) (g : α → α → α)
  /-- Nueva variable local con el valor `k` de la pila (un argumento), y cerrar la última. -/
  | abre (k : Nat) | cierra

structure Estado (α : Type) where
  h : Monton α
  pila : List (Valor α)
  vars : List (Valor α)

structure EstadoPuro (α : Type) where
  pila : List (Puro α)
  vars : List (Puro α)

/-- `value_pair` y luego `value_append` con cada uno de los demás. -/
def arma (N : Numeros α) (h : Monton α) : List (Valor α) → Option (Monton α × Valor α)
  | a :: b :: r => do
    let s ← pareja N h a b true
    r.foldlM (fun s v => agrega N s.1 s.2 v true) s
  | _ => none

def paso (N : Numeros α) (s : Estado α) : Instr α → Option (Estado α)
  | .num x => some { s with pila := .num x :: s.pila }
  | .lee i => do
    let v ← s.vars[i]?
    let h ← retiene s.h v
    return { s with h, pila := v :: s.pila }
  | .guarda i => do
    let v ← s.pila.head?
    let viejo ← s.vars[i]?
    let h ← retiene s.h v
    let h ← suelta h viejo
    return { s with h, vars := s.vars.set i v }
  | .quita => match s.pila with
    | v :: r => (suelta s.h v).map ({ s with h := ·, pila := r })
    | _ => none
  | .quitaBajo => match s.pila with
    | v :: w :: r => (suelta s.h w).map ({ s with h := ·, pila := v :: r })
    | _ => none
  | .vacia => let r := nueva s.h []; some { s with h := r.1, pila := r.2 :: s.pila }
  | .lista n => (arma N s.h (s.pila.take n).reverse).map fun r =>
      { s with h := r.1, pila := r.2 :: s.pila.drop n }
  | .mapea f => match s.pila with
    | v :: r => (mapea N s.h f v true).map fun q => { s with h := q.1, pila := q.2 :: r }
    | _ => none
  | .opera f => match s.pila with
    | b :: a :: r => (opera N s.h f a b true).map fun q => { s with h := q.1, pila := q.2 :: r }
    | _ => none
  | .indexa => match s.pila with
    | i :: v :: r => (indexa N s.h v i).map fun q => { s with h := q.1, pila := q.2 :: r }
    | _ => none
  | .ponItem j g => match s.pila with
    | x :: i :: r => do
      let v ← s.vars[j]?
      let q ← ponItem N s.h v i g x true
      return { h := q.1, pila := q.2.2 :: r, vars := s.vars.set j q.2.1 }
    | _ => none
  | .abre k => do
    let v ← s.pila[k]?
    let h ← retiene s.h v
    return { s with h, vars := s.vars ++ [v] }
  | .cierra => do
    let v ← s.vars.getLast?
    let h ← suelta s.h v
    return { s with h, vars := s.vars.dropLast }

/-- La misma instrucción cuando cada valor es independiente. `none` es un programa mal formado
(falta un valor en la pila o no existe la variable), que la gramática no produce. -/
def pasoPuro (N : Numeros α) (s : EstadoPuro α) : Instr α → Option (EstadoPuro α)
  | .num x => some { s with pila := .num x :: s.pila }
  | .lee i => (s.vars[i]?).map fun v => { s with pila := v :: s.pila }
  | .guarda i => match s.pila.head?, s.vars[i]? with
    | some v, some _ => some { s with vars := s.vars.set i v }
    | _, _ => none
  | .quita => match s.pila with
    | _ :: r => some { s with pila := r }
    | _ => none
  | .quitaBajo => match s.pila with
    | v :: _ :: r => some { s with pila := v :: r }
    | _ => none
  | .vacia => some { s with pila := .lista [] :: s.pila }
  | .lista n =>
    if 2 ≤ n ∧ n ≤ s.pila.length then
      some { s with pila := .lista ((s.pila.take n).reverse.map (Puro.numero N)) :: s.pila.drop n }
    else none
  | .mapea f => match s.pila with
    | v :: r => some { s with pila := v.mapea N f true :: r }
    | _ => none
  | .opera f => match s.pila with
    | b :: a :: r => some { s with pila := Puro.opera N f true a b :: r }
    | _ => none
  | .indexa => match s.pila with
    | i :: v :: r => some { s with pila := Puro.indexa N v i :: r }
    | _ => none
  | .ponItem j g => match s.pila with
    | x :: i :: r => (s.vars[j]?).map fun v =>
        let q := Puro.ponItem N v i g x true
        { pila := q.2 :: r, vars := s.vars.set j q.1 }
    | _ => none
  | .abre k => (s.pila[k]?).map fun v => { s with vars := s.vars ++ [v] }
  | .cierra => if s.vars = [] then none else some { s with vars := s.vars.dropLast }

def Estado.bien (s : Estado α) : Prop := Cuenta s.h (s.pila ++ s.vars)

def Estado.puro (N : Numeros α) (s : Estado α) : EstadoPuro α :=
  ⟨s.pila.map (abs N s.h), s.vars.map (abs N s.h)⟩

theorem resto_ok : ∀ (r : List (Valor α)) (h : Monton α) (p : Nat) (xs : List α),
    Cuenta h (.lista p :: (r ++ D)) → cuantos p (r ++ D) = 0 →
    abs N h (.lista p) = .lista xs → 2 ≤ xs.length →
    ∃ h' q, r.foldlM (fun s v => agrega N s.1 s.2 v true) (h, .lista p) = some (h', .lista q) ∧
      Cuenta h' (.lista q :: D) ∧ Igual N h h' D ∧
      abs N h' (.lista q) = .lista (xs ++ r.map (fun v => (abs N h v).numero N))
  | [], h, p, xs, hc, _, hx, _ => ⟨h, p, rfl, hc, .refl, by simpa using hx⟩
  | v :: r, h, p, xs, hc, h0, hx, h2 => by
    obtain ⟨h1, _, e1, hc1, hi1, hr⟩ := agrega_ok (N := N) hc h0 hx h2 true
    rcases hr with ⟨q, rfl, hq, ha⟩ | ⟨hf, _⟩
    · obtain ⟨h', q', e', hc', hi', ha'⟩ := resto_ok r h1 q _ hc1 hq ha (by simp; omega)
      refine ⟨h', q', ?_, hc', fun d hd => ?_, ?_⟩
      · rw [List.foldlM_cons, e1]; exact e'
      · rw [hi' d hd, hi1 d (List.mem_append_right _ hd)]
      · rw [ha', List.map_cons, List.append_assoc]
        congr 2
        simp only [List.singleton_append, List.cons.injEq, true_and]
        exact List.map_congr_left (fun d hd => by rw [hi1 d (List.mem_append_left _ hd)])
    · simp at hf

theorem arma_ok {vs : List (Valor α)} (h2 : 2 ≤ vs.length) (hc : Cuenta h (vs ++ D)) :
    ∃ h' r, arma N h vs = some (h', r) ∧ Cuenta h' (r :: D) ∧ Igual N h h' D ∧
      abs N h' r = .lista (vs.map (fun v => (abs N h v).numero N)) := by
  match vs, h2 with
  | a :: b :: r, _ =>
    obtain ⟨h1, l, e1, hc1, hi1, ha1, hu⟩ := pareja_ok (N := N) (D := r ++ D) hc true
    cases l with
    | num x => simp [abs, lee, Puro.creada] at ha1
    | lista p =>
      -- El resultado de `value_pair` acaba de crearse: tiene un solo dueño.
      have hz := hu p rfl
      obtain ⟨h', q, e', hc', hi', ha'⟩ := resto_ok r h1 p _ hc1 hz ha1 (by simp)
      refine ⟨h', _, by simp only [arma, e1]; exact e', hc', fun d hd => ?_, ?_⟩
      · rw [hi' d hd, hi1 d (List.mem_append_right _ hd)]
      · rw [ha']
        simp only [List.map_cons, List.cons_append, List.nil_append]
        congr 3
        exact List.map_congr_left (fun d hd => by rw [hi1 d (List.mem_append_left _ hd)])

theorem parte {β : Type} {l : List β} {i : Nat} {v : β} (h : l[i]? = some v) :
    ∃ a b, l = a ++ v :: b ∧ a.length = i := by
  obtain ⟨hi, rfl⟩ := List.getElem?_eq_some_iff.mp h
  exact ⟨l.take i, l.drop (i + 1), by simp, by rw [List.length_take]; omega⟩

theorem set_medio {β : Type} (v w : β) (b : List β) : ∀ a : List β,
    (a ++ v :: b).set a.length w = a ++ w :: b
  | [] => rfl
  | x :: a => by simp [set_medio v w b a]

theorem al_frente (p a b : List (Valor α)) (v : Valor α) :
    (p ++ (a ++ v :: b)).Perm (v :: (p ++ (a ++ b))) :=
  (List.Perm.append_left p List.perm_middle).trans List.perm_middle

theorem Igual.partes {h' : Monton α} {a b : List (Valor α)} (hi : Igual N h h' (a ++ b)) :
    a.map (abs N h') = a.map (abs N h) ∧ b.map (abs N h') = b.map (abs N h) :=
  ⟨List.map_congr_left fun d hd => hi d (List.mem_append_left _ hd),
   List.map_congr_left fun d hd => hi d (List.mem_append_right _ hd)⟩

/-- Una instrucción: la memoria se usa bien, los contadores siguen exactos y el resultado es el
de la máquina en la que nada se comparte. -/
theorem paso_ok {s : Estado α} (hb : s.bien) {i : Instr α} {t : EstadoPuro α}
    (ht : pasoPuro N (s.puro N) i = some t) :
    ∃ s', paso N s i = some s' ∧ s'.bien ∧ s'.puro N = t := by
  obtain ⟨h, pila, vars⟩ := s
  simp only [Estado.bien] at hb
  cases i with
  | num x =>
    simp [pasoPuro, Estado.puro] at ht; subst ht
    exact ⟨_, rfl, Cuenta.num.mpr hb, rfl⟩
  | lee i =>
    simp [pasoPuro, Estado.puro] at ht
    obtain ⟨v, hv, rfl⟩ := ht
    obtain ⟨h', e, hc, hi⟩ := retiene_ok (N := N) hb
      (List.mem_append_right _ (List.mem_of_getElem? hv))
    refine ⟨⟨h', v :: pila, vars⟩, by simp [paso, hv, e], hc, ?_⟩
    simp only [Estado.puro, List.map_cons, hi.cola.partes.1, hi.cola.partes.2, hi v (by simp)]
  | guarda i =>
    cases pila with
    | nil => simp [pasoPuro, Estado.puro] at ht
    | cons v pila =>
      cases hv : vars[i]? with
      | none => simp [pasoPuro, Estado.puro, hv] at ht
      | some w =>
        simp [pasoPuro, Estado.puro, hv] at ht; subst ht
        obtain ⟨a, b, rfl, rfl⟩ := parte hv
        obtain ⟨h1, e1, hc1, hi1⟩ := retiene_ok (N := N) hb (v := v) (by simp)
        have hp : (v :: (v :: pila ++ (a ++ w :: b))).Perm (w :: (v :: pila ++ (a ++ v :: b))) :=
          (al_frente (v :: v :: pila) a b w).trans (.cons _ (al_frente (v :: pila) a b v).symm)
        obtain ⟨h2, e2, hc2, hi2⟩ := suelta_ok (N := N) (hc1.perm hp)
        refine ⟨⟨h2, v :: pila, a ++ v :: b⟩, by simp [paso, e1, e2], hc2, ?_⟩
        have hall : Igual N h h2 (v :: pila ++ (a ++ v :: b)) := fun d hd => by
          rw [hi2 d hd]
          apply hi1
          simp at hd ⊢
          rcases hd with h | h | h | h | h <;> simp [h]
        have := hall.partes
        have hs : (a.map (abs N h) ++ abs N h w :: b.map (abs N h)).set a.length (abs N h v) =
            a.map (abs N h) ++ abs N h v :: b.map (abs N h) := by
          have := set_medio (abs N h w) (abs N h v) (b.map (abs N h)) (a.map (abs N h))
          rwa [List.length_map] at this
        simp only [Estado.puro, this.1, this.2]
        simp [hs]
  | quita =>
    cases pila with
    | nil => simp [pasoPuro, Estado.puro] at ht
    | cons v pila =>
      simp [pasoPuro, Estado.puro] at ht; subst ht
      obtain ⟨h1, e1, hc1, hi1⟩ := suelta_ok (N := N) hb
      exact ⟨⟨h1, pila, vars⟩, by simp [paso, e1], hc1,
        by simp only [Estado.puro, hi1.partes.1, hi1.partes.2]⟩
  | quitaBajo =>
    match pila with
    | [] => simp [pasoPuro, Estado.puro] at ht
    | [_] => simp [pasoPuro, Estado.puro] at ht
    | v :: w :: pila =>
      simp [pasoPuro, Estado.puro] at ht; subst ht
      obtain ⟨h1, e1, hc1, hi1⟩ := suelta_bajo (N := N) hb
      have := Igual.partes (a := v :: pila) hi1
      exact ⟨⟨h1, v :: pila, vars⟩, by simp [paso, e1], hc1,
        by simp only [Estado.puro, this.1, this.2]; rfl⟩
  | vacia =>
    simp [pasoPuro, Estado.puro] at ht; subst ht
    have hr := nueva_ok (N := N) (items := []) hb (by simp)
    exact ⟨_, rfl, hr.1,
      by simp only [Estado.puro, List.map_cons, hr.2.1.partes.1, hr.2.1.partes.2, hr.2.2]⟩
  | lista n =>
    simp only [pasoPuro, Estado.puro, List.length_map] at ht
    split at ht
    · next hn =>
      simp at ht; subst ht
      have hp : (pila ++ vars).Perm ((pila.take n).reverse ++ (pila.drop n ++ vars)) := by
        have : pila ++ vars = pila.take n ++ (pila.drop n ++ vars) := by
          rw [← List.append_assoc, List.take_append_drop]
        rw [this]
        exact List.Perm.append_right _ (List.reverse_perm _).symm
      obtain ⟨h1, r, e1, hc1, hi1, ha1⟩ := arma_ok (N := N) (vs := (pila.take n).reverse)
        (by simp; omega) (hb.perm hp)
      refine ⟨⟨h1, r :: pila.drop n, vars⟩, by simp [paso, e1], hc1, ?_⟩
      simp only [Estado.puro, List.map_cons, hi1.partes.1, hi1.partes.2, ha1]
      simp [List.map_take, List.map_drop, List.map_reverse, Function.comp_def]
    · simp at ht
  | mapea f =>
    cases pila with
    | nil => simp [pasoPuro, Estado.puro] at ht
    | cons v pila =>
      simp [pasoPuro, Estado.puro] at ht; subst ht
      obtain ⟨h1, r, e1, hc1, hi1, ha1⟩ := mapea_ok (N := N) hb f true
      exact ⟨⟨h1, r :: pila, vars⟩, by simp [paso, e1], hc1,
        by simp only [Estado.puro, List.map_cons, hi1.partes.1, hi1.partes.2, ha1]⟩
  | opera f =>
    match pila with
    | [] => simp [pasoPuro, Estado.puro] at ht
    | [_] => simp [pasoPuro, Estado.puro] at ht
    | b :: a :: pila =>
      simp [pasoPuro, Estado.puro] at ht; subst ht
      obtain ⟨h1, r, e1, hc1, hi1, ha1⟩ := opera_ok (N := N) (hb.perm (.swap _ _ _)) f true
      exact ⟨⟨h1, r :: pila, vars⟩, by simp [paso, e1], hc1,
        by simp only [Estado.puro, List.map_cons, hi1.partes.1, hi1.partes.2, ha1]⟩
  | indexa =>
    match pila with
    | [] => simp [pasoPuro, Estado.puro] at ht
    | [_] => simp [pasoPuro, Estado.puro] at ht
    | i :: v :: pila =>
      simp [pasoPuro, Estado.puro] at ht; subst ht
      obtain ⟨h1, r, e1, hc1, hi1, ha1⟩ := indexa_ok (N := N) (hb.perm (.swap _ _ _))
      exact ⟨⟨h1, r :: pila, vars⟩, by simp [paso, e1], hc1,
        by simp only [Estado.puro, List.map_cons, hi1.partes.1, hi1.partes.2, ha1]⟩
  | ponItem j g =>
    match pila with
    | [] => simp [pasoPuro, Estado.puro] at ht
    | [_] => simp [pasoPuro, Estado.puro] at ht
    | x :: i :: pila =>
      simp [pasoPuro, Estado.puro] at ht
      obtain ⟨v, hv, rfl⟩ := ht
      obtain ⟨a, b, rfl, rfl⟩ := parte hv
      have hp : (x :: i :: pila ++ (a ++ v :: b)).Perm (v :: i :: x :: (pila ++ (a ++ b))) :=
        (al_frente (x :: i :: pila) a b v).trans (.cons _ (.swap _ _ _))
      obtain ⟨h1, v', r, cop, e1, hc1, hi1, hcop, ha1⟩ := ponItem_ok (N := N) (hb.perm hp) g true
      rw [hcop rfl] at ha1
      have hp' : (v' :: r :: (pila ++ (a ++ b))).Perm (r :: pila ++ (a ++ v' :: b)) :=
        (al_frente (r :: pila) a b v').symm
      refine ⟨⟨h1, r :: pila, a ++ v' :: b⟩, by simp [paso, e1], hc1.perm hp', ?_⟩
      have h2 := hi1.partes
      have h3 := Igual.partes (fun d hd => hi1 d (List.mem_append_right _ hd))
      have hs := set_medio (abs N h v) (Puro.ponItem N (abs N h v) (abs N h i) g (abs N h x) true).1
        (b.map (abs N h)) (a.map (abs N h))
      rw [List.length_map] at hs
      simp only [Estado.puro, List.map_cons, List.map_append, h2.1, h3.1, h3.2, hs]
      rw [← ha1]
  | abre k =>
    simp [pasoPuro, Estado.puro] at ht
    obtain ⟨v, hv, rfl⟩ := ht
    obtain ⟨h1, e1, hc1, hi1⟩ := retiene_ok (N := N) hb
      (List.mem_append_left _ (List.mem_of_getElem? hv))
    have hp : (v :: (pila ++ vars)).Perm (pila ++ (vars ++ [v])) := by
      rw [← List.append_assoc]; exact (List.perm_append_singleton _ _).symm
    refine ⟨⟨h1, pila, vars ++ [v]⟩, by simp [paso, hv, e1], hc1.perm hp, ?_⟩
    simp only [Estado.puro, List.map_append, List.map_cons, List.map_nil, hi1.cola.partes.1,
      hi1.cola.partes.2, hi1 v (by simp)]
  | cierra =>
    rcases List.eq_nil_or_concat vars with rfl | ⟨vs, v, rfl⟩
    · simp [pasoPuro, Estado.puro] at ht
    · simp only [List.concat_eq_append] at *
      simp [pasoPuro, Estado.puro] at ht; subst ht
      have hp : (pila ++ (vs ++ [v])).Perm (v :: (pila ++ vs)) := by
        rw [← List.append_assoc]; exact List.perm_append_singleton _ _
      obtain ⟨h1, e1, hc1, hi1⟩ := suelta_ok (N := N) (hb.perm hp)
      exact ⟨⟨h1, pila, vs⟩, by simp [paso, e1], hc1,
        by simp only [Estado.puro, hi1.partes.1, hi1.partes.2]⟩

def inicial (vars : List α) : Estado α := ⟨⟨fun _ => none, 0⟩, [], vars.map .num⟩

theorem inicial_bien (vars : List α) : (inicial vars).bien := by
  have : ∀ p, cuantos p (vars.map Valor.num) = 0 := by
    intro p; induction vars with
    | nil => rfl
    | cons x r ih => simpa using ih
  exact ⟨fun p c h => by simp [inicial] at h, fun p _ => this p, fun _ _ => rfl⟩

/-- Programas enteros desde la sesión recién abierta. Ninguno toca memoria liberada, libera dos
veces ni pierde una lista, y todas las variables valen lo mismo que si cada una tuviera su
propia copia. -/
theorem programa_ok (vars : List α) (is : List (Instr α)) {t : EstadoPuro α}
    (ht : is.foldlM (pasoPuro N) ((inicial vars).puro N) = some t) :
    ∃ s, is.foldlM (paso N) (inicial vars) = some s ∧ s.bien ∧ s.puro N = t := by
  have : ∀ (is : List (Instr α)) (s : Estado α), s.bien →
      is.foldlM (pasoPuro N) (s.puro N) = some t →
      ∃ s', is.foldlM (paso N) s = some s' ∧ s'.bien ∧ s'.puro N = t := by
    intro is
    induction is with
    | nil => intro s hb h; simp at h; exact ⟨s, rfl, hb, h⟩
    | cons i is ih =>
      intro s hb h
      rw [List.foldlM_cons] at h
      cases hp : pasoPuro N (s.puro N) i with
      | none => rw [hp] at h; simp at h
      | some t' =>
        obtain ⟨s', e, hb', rfl⟩ := paso_ok hb hp
        rw [hp] at h
        obtain ⟨s'', e', r⟩ := ih s' hb' h
        exact ⟨s'', by rw [List.foldlM_cons, e]; exact e', r⟩
  exact this is _ (inicial_bien vars) ht

/-- Sin fugas: cuando ya no queda ningún dueño, no queda ninguna lista. -/
theorem sin_fugas (hc : Cuenta h ([] : List (Valor α))) : ∀ p, h.celda p = none := by
  intro p
  cases e : h.celda p with
  | none => rfl
  | some c => have := hc.vivas p c e; simp [cuantos] at this; omega

/-- `w = v; v[0] = 5` no altera `w`: el caso que da nombre a este archivo. -/
theorem copia_independiente {p k : Nat} {x y : α} {xs : List α} (hc : Cuenta h D)
    (hv : (.lista p : Valor α) ∈ D) (hxs : abs N h (.lista p) = .lista xs)
    (hk : N.pos y = some k) (hlt : k < xs.length) :
    ∃ h1 h2 v' r, retiene h (.lista p) = some h1 ∧
      ponItem N h1 (.lista p) (.num y) (fun _ x => x) (.num x) true = some (h2, v', r) ∧
      abs N h2 v' = .lista (xs.set k x) ∧ Igual N h h2 D := by
  obtain ⟨h1, e1, hc1, hi1⟩ := retiene_ok (N := N) hc hv
  have hc1' : Cuenta h1 (.lista p :: .num y :: .num x :: D) :=
    ((Cuenta.num.mpr (Cuenta.num.mpr hc1)).perm
      ((List.Perm.cons _ (.swap _ _ _)).trans (.swap _ _ _))).perm
      (.cons _ (.swap _ _ _))
  obtain ⟨h2, v', r, cop, e2, _, hi2, hcop, ha⟩ := ponItem_ok (N := N) hc1' (fun _ x => x) true
  refine ⟨h1, h2, v', r, e1, e2, ?_, hi1.cola.trans hi2⟩
  rw [hcop rfl, hi1 (.lista p) (by simp), hxs] at ha
  have hb : busca N (Puro.num y) xs.length = some k := by simp [busca, hk, hlt]
  have hf := congrArg Prod.fst ha
  simpa [Puro.ponItem, Puro.elementos, hb] using hf

end Listas
