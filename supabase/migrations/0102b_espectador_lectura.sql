-- 0102b · La app lee miembros.espectador: miembros tiene permisos por columna (0006), hay que darlo aparte.
grant select (espectador) on miembros to authenticated;
