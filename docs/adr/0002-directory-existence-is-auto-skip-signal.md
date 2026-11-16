# Treat exact directory existence as the automatic-skip signal

- **Status**: accepted

Automatic source matching treats `LibraryRoot/<RJxxxx>` as a Downloaded Work and never checks or repairs its contents. To prevent an interrupted download from creating that completion signal, new downloads are assembled under the program directory and only exposed as the exact Work Root after all selected files succeed. Manual redownload uses Overlay Download semantics: selected files replace matching paths in the existing Work Root while unselected files remain. This deliberately gives up file integrity verification and automatic repair in exchange for a simple, predictable library rule.
