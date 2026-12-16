from pydantic_settings import BaseSettings, SettingsConfigDict

#"lmstudio-community/gemma-4-E4B-it-GGUF/gemma-4-E4B-it-Q4_K_M.gguf"
class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=(".env", "../.env"),
        extra="ignore",
    )

    django_secret_key: str = "django-insecure-change-me-in-production"
    jwt_algorithm: str = "HS256"
    core_django_url: str = "http://localhost:8000/api"
    duckdb_path: str = "data_lake/analytics.duckdb"
    allowed_origins: list[str] = ["*"]
    model_path: str = (
        "/home/rribeiro/.var/app/ai.lmstudio.lm-studio/.lmstudio/models/"
        "lmstudio-community/gemma-4-E4B-it-GGUF/gemma-4-E4B-it-Q4_K_M.gguf"
    )
    llm_n_ctx: int = 8192
    llm_style_instruction: str = (
        "Seja extremamente sucinto, direto e objetivo. "
        "Evite introduções longas, rodeios ou repetições. Vá direto ao ponto."
    )


settings = Settings()
