# Rapport du projet

Rapport du projet Terraform 5 (Infrastructure Cloud avec CI/CD), en LaTeX.

- Source : `rapport.tex` (classe `article`, 12 pt, francais).
- PDF livre : `rapport.pdf`, regenere a partir du source.
- Figures : captures lues dans `../docs/captures/` (chemin fixe par `\graphicspath`),
  a compiler donc depuis ce repertoire `rapport/`.

## Compiler

Prerequis : une distribution LaTeX (MiKTeX sous Windows, TeX Live sous Linux/macOS) avec
`latexmk`, et les paquets babel-french, lmodern, tikz, listings, tabularx, booktabs,
subcaption, float, enumitem, hyphenat, hyperref. MiKTeX installe les paquets manquants a
la premiere compilation.

Depuis la racine du depot :

```powershell
cd rapport
latexmk -pdf -interaction=nonstopmode rapport.tex
```

`latexmk` enchaine les passes necessaires (table des matieres, table des figures,
renvois). Sans `latexmk`, lancer `pdflatex rapport.tex` trois fois.

Nettoyer les fichiers auxiliaires (ignores par git) :

```powershell
latexmk -c
```

## Notes

- Les recadrages des captures sont exprimes en pixels (`trim=...px`) : `\pdfpxdimen` vaut
  0,6 bp pour les captures a 120 dpi, et 0,75 bp localement pour celles a 96 dpi
  (`\dpiQuatreVingtSeize`).
- Le schema d'architecture (figure 1) est dessine en TikZ dans le source ; il reprend
  `docs/architecture.md`.
