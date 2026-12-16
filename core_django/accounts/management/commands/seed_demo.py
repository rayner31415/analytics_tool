from django.core.management.base import BaseCommand

from accounts.models import Agency, Client, Country, User


class Command(BaseCommand):
    help = "Popula dados mock de países, agências, clientes e usuários para demonstração."

    def handle(self, *args, **options):
        countries_data = [
            {"name": "Brasil", "code": "BR"},
            {"name": "Estados Unidos", "code": "US"},
            {"name": "Portugal", "code": "PT"},
        ]
        countries = {}
        for item in countries_data:
            obj, _ = Country.objects.get_or_create(
                code=item["code"],
                defaults={"name": item["name"]},
            )
            countries[item["code"]] = obj

        agencies_data = [
            {"name": "Agência Brasil", "code": "AG-BR", "country": countries["BR"]},
            {"name": "Agência Global US", "code": "AG-US", "country": countries["US"]},
            {"name": "Agência Europa", "code": "AG-PT", "country": countries["PT"]},
        ]
        agencies = {}
        for item in agencies_data:
            obj, _ = Agency.objects.get_or_create(
                code=item["code"],
                defaults={"name": item["name"], "country": item["country"]},
            )
            agencies[item["code"]] = obj

        clients_data = [
            {"name": "Banco Alfa", "code": "CLI-ALFA", "agency": agencies["AG-BR"]},
            {"name": "Varejo Beta", "code": "CLI-BETA", "agency": agencies["AG-BR"]},
            {"name": "Tech Corp", "code": "CLI-TECH", "agency": agencies["AG-US"]},
            {"name": "Finanças Euro", "code": "CLI-EURO", "agency": agencies["AG-PT"]},
        ]
        for item in clients_data:
            Client.objects.get_or_create(
                code=item["code"],
                defaults={"name": item["name"], "agency": item["agency"]},
            )

        users_data = [
            {
                "username": "admin",
                "email": "admin@analytics.local",
                "role": User.Role.ADMIN,
                "country": None,
                "agency": None,
                "is_staff": True,
                "is_superuser": True,
            },
            {
                "username": "manager_global",
                "email": "global@analytics.local",
                "role": User.Role.MANAGER_GLOBAL,
                "country": None,
                "agency": None,
            },
            {
                "username": "manager_br",
                "email": "manager.br@analytics.local",
                "role": User.Role.MANAGER_CLIENT,
                "country": countries["BR"],
                "agency": agencies["AG-BR"],
            },
            {
                "username": "analista_br",
                "email": "analista.br@analytics.local",
                "role": User.Role.ANALYST,
                "country": countries["BR"],
                "agency": agencies["AG-BR"],
            },
            {
                "username": "bi_br",
                "email": "bi.br@analytics.local",
                "role": User.Role.BI,
                "country": countries["BR"],
                "agency": agencies["AG-BR"],
            },
            {
                "username": "ds_us",
                "email": "ds.us@analytics.local",
                "role": User.Role.DATA_SCIENTIST,
                "country": countries["US"],
                "agency": agencies["AG-US"],
            },
        ]

        for item in users_data:
            user, created = User.objects.get_or_create(
                username=item["username"],
                defaults={
                    "email": item["email"],
                    "role": item["role"],
                    "country": item["country"],
                    "agency": item["agency"],
                    "is_staff": item.get("is_staff", False),
                    "is_superuser": item.get("is_superuser", False),
                },
            )
            user.is_active = True
            user.set_password("demo1234")
            user.save()

        self.stdout.write(
            self.style.SUCCESS(
                "Dados de demonstração criados (senha padrão: demo1234)."
            )
        )

