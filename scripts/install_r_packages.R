# Instala os principais pacotes de análise de dados, estatística e gráficos em R.
# Execução: Rscript scripts/install_r_packages.R

lib_user <- Sys.getenv("R_LIBS_USER")
if (nzchar(lib_user) && !dir.exists(lib_user)) {
  dir.create(lib_user, recursive = TRUE, showWarnings = FALSE)
}
if (nzchar(lib_user)) {
  .libPaths(unique(c(lib_user, .libPaths())))
}

options(
  repos = c(CRAN = "https://cloud.r-project.org"),
  Ncpus = max(1L, parallel::detectCores(logical = TRUE) - 1L)
)

groups <- list(
  "Manipulação & Dados" = c(
    "dplyr", "tidyr", "lubridate", "stringr", "forcats", "purrr",
    "data.table", "jsonlite", "readxl"
  ),
  "Visualização & Gráficos" = c(
    "ggplot2", "scales", "patchwork", "ggrepel", "ggthemes",
    "viridis", "corrplot", "RColorBrewer"
  ),
  "Estatística & Econometria" = c(
    "broom", "car", "lmtest", "sandwich", "psych", "nortest", "rstatix", "moments"
  ),
  "Séries Temporais & Previsão" = c(
    "zoo", "xts", "tseries", "forecast"
  ),
  "Machine Learning" = c(
    "glmnet", "randomForest", "caret"
  )
)

installed <- rownames(installed.packages())
all_pkgs <- unique(unlist(groups, use.names = FALSE))
missing_pkgs <- setdiff(all_pkgs, installed)

cat("Biblioteca destino:", .libPaths()[1], "\n")
cat("Total de pacotes alvo:", length(all_pkgs), "\n")
cat("Já instalados:", length(all_pkgs) - length(missing_pkgs), "\n")
cat("Faltando instalar:", length(missing_pkgs), "\n\n")

if (length(missing_pkgs) == 0) {
  cat("Todos os pacotes já estão instalados!\n")
  quit(status = 0)
}

for (grp_name in names(groups)) {
  to_install <- setdiff(groups[[grp_name]], rownames(installed.packages()))
  if (length(to_install) == 0) next
  cat(sprintf("=== Instalando [%s]: %s ===\n", grp_name, paste(to_install, collapse = ", ")))
  tryCatch(
    install.packages(to_install, lib = .libPaths()[1], dependencies = c("Depends", "Imports", "LinkingTo")),
    error = function(e) cat("Erro no grupo", grp_name, ":", conditionMessage(e), "\n")
  )
}

final_installed <- rownames(installed.packages())
ok <- intersect(all_pkgs, final_installed)
fail <- setdiff(all_pkgs, final_installed)

cat("\n========================================\n")
cat(sprintf("Resumo: %d/%d instalados com sucesso.\n", length(ok), length(all_pkgs)))
if (length(fail) > 0) {
  cat("Pacotes que falharam:", paste(fail, collapse = ", "), "\n")
}
cat("========================================\n")

