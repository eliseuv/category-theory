import Lean
import Cat

/-!
# `render_notes`

Renders `notes/` for the website against the compiled library, so the notes
can only show Lean that exists in the same commit.

    lake exe render_notes [--source-url <url>] [<notes-dir> [<out-dir>]]

Defaults: `notes` and `.lake/site-notes/notes`. Every markdown file is
copied with each `{{ lean(decl="Cat.X") }}` replaced by the declaration's
source, sliced from its `.lean` file by the ranges Lean records in the
`.olean`, so it carries its docstring and attributes. With `--source-url`
(a URL ending in `blob/<commit>`) each snippet links to those lines. `decl`
links into the API docs are left in place but must also name a real
declaration. Any unknown name fails the render, with its file and line.

Only declarations of this library can be embedded: their source is in this
repository at a path that follows from the module name.
-/

open Lean

namespace RenderNotes

/-- Splits `s` at the first occurrence of `pattern`. -/
def splitOnce (pattern s : List Char) : Option (List Char × List Char) :=
  go [] s
where
  go (before : List Char) : List Char → Option (List Char × List Char)
    | [] => none
    | rest@(c :: cs) =>
      if pattern.isPrefixOf rest then some (before.reverse, rest.drop pattern.length)
      else go (c :: before) cs

/-- A shortcode call `{{ name(key="value", …) }}`, as found in the text. -/
structure Call where
  shortcode : String
  args : List (String × String)
  /-- The call's text, including the braces, to keep it unchanged. -/
  source : String

/-- Parses `key="value", key='value'` pairs. -/
partial def parseArgs (s : List Char) : Option (List (String × String)) := do
  let s := s.dropWhile fun c => c.isWhitespace || c == ','
  if s.isEmpty then return []
  let (key, afterKey) ← splitOnce ['='] s
  let afterKey := afterKey.dropWhile Char.isWhitespace
  let quote ← afterKey.head?
  guard (quote == '"' || quote == '\'')
  let (value, rest) ← splitOnce [quote] afterKey.tail
  let key := String.ofList (key.filter (!·.isWhitespace))
  return (key, String.ofList value) :: (← parseArgs rest)

/-- Parses the inside of `{{ … }}`: a shortcode name followed by its arguments. -/
def parseCall (inner : List Char) : Option Call := do
  let inner := (inner.dropWhile fun c => c.isWhitespace || c == '-').reverse
    |>.dropWhile (fun c => c.isWhitespace || c == '-') |>.reverse
  let (name, afterName) ← splitOnce ['('] inner
  guard (afterName.getLast? == some ')')
  let args ← parseArgs afterName.dropLast
  return { shortcode := String.ofList (name.filter (!·.isWhitespace)), args, source := "" }

/-- Text and shortcode calls, in order. Unparsable `{{` is kept as text. -/
partial def segments (text : String) : List (Sum String Call) :=
  go [] text.toList
where
  go (acc : List (Sum String Call)) : List Char → List (Sum String Call)
    | chars =>
      match splitOnce ['{', '{'] chars with
      | none => (Sum.inl (String.ofList chars) :: acc).reverse
      | some (before, afterOpen) =>
        let acc := Sum.inl (String.ofList before) :: acc
        match splitOnce ['}', '}'] afterOpen with
        | none => (Sum.inl ("{{" ++ String.ofList afterOpen) :: acc).reverse
        | some (inner, rest) =>
          let source := "{{" ++ String.ofList inner ++ "}}"
          match parseCall inner with
          | some call => go (Sum.inr { call with source } :: acc) rest
          | none => go (Sum.inl source :: acc) rest

/-- The line a character offset falls on, counting from 1. -/
def lineAt (text : String) (offset : Nat) : Nat :=
  (text.toList.take offset).count '\n' + 1

/-- Where `decl` is defined: its module's source path and its line range. -/
def locate (env : Environment) (decl : Name) : IO (Option (System.FilePath × Nat × Nat)) := do
  let some moduleIdx := env.getModuleIdxFor? decl | return none
  let module := env.allImportedModuleNames[moduleIdx.toNat]!
  unless module.getRoot == `Cat do return none
  let context : Core.Context := { fileName := "", fileMap := default }
  let (ranges, _) ← (findDeclarationRanges? decl : CoreM _).toIO context { env }
  let some ranges := ranges | return none
  let path := (System.mkFilePath (module.components.map toString)).addExtension "lean"
  return some (path, ranges.range.pos.line, ranges.range.endPos.line)

/-- The source lines `first` to `last` of a file, counting from 1. -/
def sourceLines (path : System.FilePath) (first last : Nat) : IO String := do
  let lines := (← IO.FS.readFile path).splitOn "\n"
  return "\n".intercalate ((lines.drop (first - 1)).take (last - first + 1))

def renderSnippet (sourceUrl : Option String) (path : System.FilePath)
    (first last : Nat) : IO String := do
  let code ← sourceLines path first last
  let fence := if (code.splitOn "```").length > 1 then "~~~~" else "```"
  let link := match sourceUrl with
    | some url =>
      s!"\n<p class=\"lean-source\"><a href=\"{url}/{path}#L{first}-L{last}\">{path}</a></p>\n"
    | none => ""
  return s!"{fence}lean\n{code}\n{fence}\n{link}"

/-- Renders one page, returning the new text or the errors found in it. -/
def renderPage (env : Environment) (sourceUrl : Option String) (file : System.FilePath)
    (text : String) : IO (Except (List String) String) := do
  let mut out := ""
  let mut errors : List String := []
  -- Characters of `text` before the current segment, for error positions.
  let mut consumed := 0
  for segment in segments text do
    match segment with
    | .inl chunk =>
      out := out ++ chunk
      consumed := consumed + chunk.length
    | .inr call =>
      let line := lineAt text consumed
      consumed := consumed + call.source.length
      let at_ := s!"{file}:{line}"
      match call.shortcode, call.args.lookup "name", call.args.lookup "decl" with
      | "decl", some name, _ =>
        unless env.contains name.toName do
          errors := errors ++ [s!"{at_}: decl: unknown declaration {name}"]
        out := out ++ call.source
      | "lean", _, some name =>
        match ← locate env name.toName with
        | some (path, first, last) =>
          -- Rendered on its own lines, so the fence opens a code block.
          out := out ++ "\n" ++ (← renderSnippet sourceUrl path first last)
        | none =>
          errors := errors ++ [s!"{at_}: lean: {name} is not a declaration of this library"]
          out := out ++ call.source
      | "lean", _, none =>
        errors := errors ++ [s!"{at_}: lean: missing decl=\"…\""]
        out := out ++ call.source
      | _, _, _ => out := out ++ call.source
  return if errors.isEmpty then .ok out else .error errors

partial def files (dir : System.FilePath) : IO (Array System.FilePath) := do
  let mut found := #[]
  for entry in ← dir.readDir do
    if ← entry.path.isDir then found := found ++ (← files entry.path)
    else found := found.push entry.path
  return found

def run (sourceUrl : Option String) (notesDir outDir : System.FilePath) : IO UInt32 := do
  unless ← notesDir.isDir do
    IO.eprintln s!"render_notes: {notesDir} is not a directory"
    return 1
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := `Cat }] {}
  if ← outDir.pathExists then IO.FS.removeDirAll outDir
  let mut errors : Array String := #[]
  for file in ← files notesDir do
    let relative := (file.toString.drop (notesDir.toString.length + 1)).toString
    let target := outDir / relative
    if let some parent := target.parent then IO.FS.createDirAll parent
    if file.extension == some "md" then
      match ← renderPage env sourceUrl file (← IO.FS.readFile file) with
      | .ok text => IO.FS.writeFile target text
      | .error found => errors := errors ++ found.toArray
    else
      IO.FS.writeBinFile target (← IO.FS.readBinFile file)
  for error in errors do IO.eprintln error
  if errors.isEmpty then
    IO.println s!"render_notes: {notesDir} -> {outDir}"
    return 0
  return 1

end RenderNotes

def main (args : List String) : IO UInt32 := do
  let (sourceUrl, positional) := match args with
    | "--source-url" :: url :: rest => (some url, rest)
    | rest => (none, rest)
  match positional with
  | [] => RenderNotes.run sourceUrl "notes" ".lake/site-notes/notes"
  | [notes] => RenderNotes.run sourceUrl notes ".lake/site-notes/notes"
  | [notes, out] => RenderNotes.run sourceUrl notes out
  | _ =>
    IO.eprintln "usage: render_notes [--source-url <url>] [<notes-dir> [<out-dir>]]"
    return 2
