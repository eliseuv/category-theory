# Category theory in Lean

A learning project: working through Emily Riehl's _Category Theory in Context_
by formalizing it from scratch in Lean 4, in the spirit of
[jwiegley's](https://github.com/jwiegley/category-theory) for Coq. Each topic
also gets a prose write-up, published as a course on
[eliseuv.dev](https://eliseuv.dev/notes/) as it becomes ready.

## Scope

- **All of Riehl**: categories, functors and natural transformations;
  equivalences; the Yoneda lemma; limits and colimits; adjunctions and the
  adjoint functor theorems; monads and Beck's monadicity theorem; Kan
  extensions.
- **Headline results machine-checked**: among them Yoneda, the equivalence of
  the two definitions of adjunction, right adjoints preserving limits, limits in
  functor categories computed pointwise, the general adjoint functor theorem,
  Beck's monadicity theorem and the pointwise formula for Kan extensions, each
  with a selection of exercises.
- **A library, not a proof dump**: a consistent API, with automation written
  here so that routine functoriality and naturality proofs are discharged
  mechanically.
- **Riehl's examples, built from scratch too**: groups, rings and modules
  (following Dummit & Foote), point-set topology (following Munkres), and a
  construction of the real numbers, so that examples like free–forgetful
  adjunctions, abelianization and the fundamental groupoid are formal rather
  than only described.

## Approach

- **Core Lean only.** No Mathlib: every definition and every proof is written
  here, which is the point of the exercise.
- **Plain equality of morphisms.** Unlike jwiegley's setoid-based Coq library,
  hom-sets use Lean's `=`; function extensionality, quotients and proof
  irrelevance make the setoid layer unnecessary.

## Building

```sh
nix develop   # or direnv; provides elan, which installs the pinned Lean toolchain
lake build
```

The notes embed the library's declarations by name rather than quoting code.
`lake exe render_notes` renders them against the compiled library into
`.lake/site-notes/`, failing on any name that doesn't exist; CI does the same
on every push to `main` and publishes the result to the website.

API documentation is generated with doc-gen4 from a separate package, so the
library itself has no dependencies, and published at
<https://eliseuv.github.io/category-theory/> on every push to `main`. To build
it locally:

```sh
cd docbuild
lake build Cat:docs
python3 -m http.server -d .lake/build/doc
```
