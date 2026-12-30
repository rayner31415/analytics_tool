# Generated manually matching 0035_mediachannel_analytics_config

from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('accounts', '0035_mediachannel_analytics_config'),
    ]

    operations = [
        migrations.AddField(
            model_name='clientmedialink',
            name='analytics_config',
            field=models.JSONField(blank=True, default=dict),
        ),
    ]

