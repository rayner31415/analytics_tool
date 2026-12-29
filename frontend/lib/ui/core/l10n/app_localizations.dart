import 'package:flutter/material.dart';

/// Application-wide localization delegate supporting Portuguese (`pt`),
/// English (`en`), and Spanish (`es`).
class AppLocalizations {
  const AppLocalizations(this.locale);

  final Locale locale;

  static AppLocalizations current = const AppLocalizations(Locale('pt'));

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  static const List<Locale> supportedLocales = [
    Locale('pt'),
    Locale('en'),
    Locale('es'),
  ];

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        current;
  }

  /// Static shorthand for translating outside a [BuildContext].
  static String tr(String ptText) => current.t(ptText);

  String get code => locale.languageCode;

  /// Translates [ptText] (Portuguese source key or phrase) into the active
  /// locale (`pt`, `en`, or `es`), falling back to [ptText] when untranslated.
  String t(String ptText) {
    if (code == 'pt') return ptText;
    final entry = _translations[ptText];
    if (entry == null) return ptText;
    return entry[code] ?? ptText;
  }

  /// Display name of a language code in its native form.
  static String languageName(String code) {
    switch (code) {
      case 'en':
        return 'English';
      case 'es':
        return 'Español';
      case 'pt':
      default:
        return 'Português';
    }
  }

  static const Map<String, Map<String, String>> _translations = {
    // ── Navigation & Shell ──────────────────────────────────────────────────
    'Dashboard': {'en': 'Dashboard', 'es': 'Panel'},
    'Usuários': {'en': 'Users', 'es': 'Usuarios'},
    'Contas': {'en': 'Accounts', 'es': 'Cuentas'},
    'SQL Editor': {'en': 'SQL Editor', 'es': 'Editor SQL'},
    'Formulários': {'en': 'Forms', 'es': 'Formularios'},
    'Administração': {'en': 'Administration', 'es': 'Administración'},
    'Data Lake': {'en': 'Data Lake', 'es': 'Data Lake'},
    'Live WS': {'en': 'Live WS', 'es': 'Live WS'},
    'Chat IA': {'en': 'AI Chat', 'es': 'Chat IA'},
    'Visual IA': {'en': 'Visual AI', 'es': 'Visual IA'},
    'Relatórios': {'en': 'Reports', 'es': 'Informes'},
    'Montar Relatório': {'en': 'Report Builder', 'es': 'Crear Informe'},
    'Canvas': {'en': 'Canvas', 'es': 'Lienzo'},
    'Meus Dashboards': {'en': 'My Dashboards', 'es': 'Mis Paneles'},
    'Auditoria': {'en': 'Audit', 'es': 'Auditoría'},
    'Servidor': {'en': 'Server', 'es': 'Servidor'},
    'Inflação MV': {'en': 'Inflation MV', 'es': 'Inflación MV'},
    'Estatística': {'en': 'Statistics', 'es': 'Estadística'},
    'Repositório': {'en': 'Repository', 'es': 'Repositorio'},
    'Fontes API': {'en': 'API Sources', 'es': 'Fuentes API'},
    'Cargas ETL': {'en': 'ETL Sync', 'es': 'Cargas ETL'},
    'Notebooks': {'en': 'Notebooks', 'es': 'Notebooks'},
    'Configurações': {'en': 'Settings', 'es': 'Configuración'},

    // ── Notebook Studio (JupyterLab) ────────────────────────────────────────
    'Executar célula (Ctrl+Enter)': {
      'en': 'Run cell (Ctrl+Enter)',
      'es': 'Ejecutar celda (Ctrl+Enter)',
    },
    'Visualizar Markdown': {'en': 'Preview Markdown', 'es': 'Vista previa Markdown'},
    'Editar Markdown': {'en': 'Edit Markdown', 'es': 'Editar Markdown'},
    'Mover para cima': {'en': 'Move up', 'es': 'Subir'},
    'Mover para baixo': {'en': 'Move down', 'es': 'Bajar'},
    'Converter para Markdown': {'en': 'Convert to Markdown', 'es': 'Convertir a Markdown'},
    'Converter para Código': {'en': 'Convert to Code', 'es': 'Convertir a Código'},
    'Inserir célula de código abaixo': {
      'en': 'Insert code cell below',
      'es': 'Insertar celda de código abajo',
    },
    'Limpar saída': {'en': 'Clear output', 'es': 'Limpiar salida'},
    'Excluir célula': {'en': 'Delete cell', 'es': 'Eliminar celda'},
    'Duplo clique para editar Markdown...': {
      'en': 'Double-click to edit Markdown...',
      'es': 'Doble clic para editar Markdown...',
    },
    'Erro ao carregar notebooks': {
      'en': 'Error loading notebooks',
      'es': 'Error al cargar notebooks',
    },
    'Notebook criado com sucesso.': {
      'en': 'Notebook created successfully.',
      'es': 'Notebook creado con éxito.',
    },
    'Erro ao criar notebook': {
      'en': 'Error creating notebook',
      'es': 'Error al crear notebook',
    },
    'Arquivo .ipynb importado com sucesso.': {
      'en': '.ipynb file imported successfully.',
      'es': 'Archivo .ipynb importado con éxito.',
    },
    'Erro ao importar .ipynb': {
      'en': 'Error importing .ipynb',
      'es': 'Error al importar .ipynb',
    },
    'Notebook salvo.': {'en': 'Notebook saved.', 'es': 'Notebook guardado.'},
    'Erro ao salvar notebook': {
      'en': 'Error saving notebook',
      'es': 'Error al guardar notebook',
    },
    'Excluir Notebook': {'en': 'Delete Notebook', 'es': 'Eliminar Notebook'},
    'Deseja excluir o notebook': {
      'en': 'Do you want to delete the notebook',
      'es': '¿Desea eliminar el notebook',
    },
    'Kernel reiniciado.': {'en': 'Kernel restarted.', 'es': 'Kernel reiniciado.'},
    'Importar .ipynb': {'en': 'Import .ipynb', 'es': 'Importar .ipynb'},
    'Exportar .ipynb': {'en': 'Export .ipynb', 'es': 'Exportar .ipynb'},
    'Buscar notebooks...': {'en': 'Search notebooks...', 'es': 'Buscar notebooks...'},
    'Nenhum notebook encontrado. Crie ou importe um .ipynb.': {
      'en': 'No notebooks found. Create or import an .ipynb file.',
      'es': 'No se encontraron notebooks. Crea o importa un archivo .ipynb.',
    },
    'células': {'en': 'cells', 'es': 'celdas'},
    'Alternar painel lateral': {'en': 'Toggle sidebar', 'es': 'Alternar panel lateral'},
    'Executar Tudo': {'en': 'Run All', 'es': 'Ejecutar Todo'},
    'Reiniciar Kernel': {'en': 'Restart Kernel', 'es': 'Reiniciar Kernel'},
    'Limpar todas as saídas': {'en': 'Clear all outputs', 'es': 'Limpiar todas las salidas'},
    'Salvo': {'en': 'Saved', 'es': 'Guardado'},
    'Notebook Studio (Python & R)': {
      'en': 'Notebook Studio (Python & R)',
      'es': 'Notebook Studio (Python y R)',
    },
    'Crie notebooks interativos ou importe arquivos .ipynb existentes com suporte a gráficos, DataFrames e widgets.': {
      'en': 'Create interactive notebooks or import existing .ipynb files with charts, DataFrames, and widgets support.',
      'es': 'Crea notebooks interactivos o importa archivos .ipynb existentes con soporte para gráficos, DataFrames y widgets.',
    },
    'Novo Notebook Python': {'en': 'New Python Notebook', 'es': 'Nuevo Notebook Python'},
    'Novo Notebook R': {'en': 'New R Notebook', 'es': 'Nuevo Notebook R'},
    'Adicionar célula de código': {'en': 'Add code cell', 'es': 'Agregar celda de código'},
    'Adicionar célula Markdown': {'en': 'Add Markdown cell', 'es': 'Agregar celda Markdown'},
    'Modo Voilà': {'en': 'Voilà Mode', 'es': 'Modo Voilà'},
    'Voltar ao Editor': {'en': 'Back to Editor', 'es': 'Volver al Editor'},
    'Publicar Dashboard': {'en': 'Publish Dashboard', 'es': 'Publicar Panel'},
    'Publicar Dashboard (Voilà)': {
      'en': 'Publish Dashboard (Voilà)',
      'es': 'Publicar Panel (Voilà)',
    },
    'Atualizar (Voilà)': {'en': 'Refresh (Voilà)', 'es': 'Actualizar (Voilà)'},
    '1 Coluna': {'en': '1 Column', 'es': '1 Columna'},
    '2 Colunas': {'en': '2 Columns', 'es': '2 Columnas'},
    'Textos Markdown': {'en': 'Markdown Texts', 'es': 'Textos Markdown'},
    'Nenhuma saída renderizada ainda.': {
      'en': 'No rendered outputs yet.',
      'es': 'Aún no hay salidas renderizadas.',
    },
    'Informe o título do dashboard.': {
      'en': 'Enter the dashboard title.',
      'es': 'Ingrese el título del panel.',
    },
    'Nenhuma célula com saída encontrada. Execute o notebook antes de publicar.': {
      'en': 'No cell with output found. Run the notebook before publishing.',
      'es': 'No se encontró ninguna celda con salida. Ejecuta el notebook antes de publicar.',
    },
    'Dashboard Voilà publicado em Meus Dashboards!': {
      'en': 'Voilà Dashboard published to My Dashboards!',
      'es': '¡Panel Voilà publicado en Mis Paneles!',
    },
    'Abrir Dashboard': {'en': 'Open Dashboard', 'es': 'Abrir Panel'},
    'Erro ao publicar dashboard': {
      'en': 'Error publishing dashboard',
      'es': 'Error al publicar el panel',
    },
    'Erro ao atualizar Voilà': {
      'en': 'Error refreshing Voilà',
      'es': 'Error al actualizar Voilà',
    },
    'Transforme as saídas, gráficos e widgets deste notebook em um dashboard executivo sem código em Meus Dashboards.': {
      'en': 'Turn this notebook outputs, charts and widgets into a code-free executive dashboard in My Dashboards.',
      'es': 'Convierte las salidas, gráficos y widgets de este notebook en un panel ejecutivo sin código en Mis Paneles.',
    },
    'Incluir células Markdown': {
      'en': 'Include Markdown cells',
      'es': 'Incluir celdas Markdown',
    },
    'Executar notebook automaticamente se sem saídas': {
      'en': 'Auto-run notebook if no outputs yet',
      'es': 'Ejecutar notebook automáticamente si no hay salidas',
    },

    // ── Top Bar, Sidebar & Quick Actions ────────────────────────────────────
    'Alternar menu principal': {'en': 'Toggle main menu', 'es': 'Alternar menú principal'},
    'Abrir menu': {'en': 'Open menu', 'es': 'Abrir menú'},
    'Pesquisar': {'en': 'Search', 'es': 'Buscar'},
    'Limpar busca': {'en': 'Clear search', 'es': 'Limpiar búsqueda'},
    'Pesquisar no Pulse': {'en': 'Search Pulse', 'es': 'Buscar en Pulse'},
    'Pesquisar métricas, usuários ou contas...': {
      'en': 'Search metrics, users or accounts...',
      'es': 'Buscar métricas, usuarios o cuentas...',
    },
    'Escolher imagem de fundo': {'en': 'Choose background image', 'es': 'Elegir imagen de fondo'},
    'Imagem de fundo e cores': {'en': 'Background image & colors', 'es': 'Imagen de fondo y colores'},
    'Nenhuma imagem encontrada em assets/images/.': {
      'en': 'No images found in assets/images/.',
      'es': 'No se encontraron imágenes en assets/images/.',
    },
    'Alterar idioma': {'en': 'Change language', 'es': 'Cambiar idioma'},
    'Idioma': {'en': 'Language', 'es': 'Idioma'},
    'Alternar tema claro/escuro': {'en': 'Toggle light/dark theme', 'es': 'Alternar tema claro/oscuro'},
    'Alternar tema': {'en': 'Toggle theme', 'es': 'Alternar tema'},
    'Mudar para tema claro': {'en': 'Switch to light theme', 'es': 'Cambiar a tema claro'},
    'Mudar para tema escuro': {'en': 'Switch to dark theme', 'es': 'Cambiar a tema oscuro'},
    'Nova ação': {'en': 'New action', 'es': 'Nueva acción'},
    'Gerenciar contas': {'en': 'Manage accounts', 'es': 'Gestionar cuentas'},
    'Workspaces': {'en': 'Workspaces', 'es': 'Espacios de trabajo'},
    'Workspace:': {'en': 'Workspace:', 'es': 'Espacio:'},
    'Workspace em foco': {'en': 'Focused workspace', 'es': 'Espacio enfocado'},
    'Ações rápidas': {'en': 'Quick actions', 'es': 'Acciones rápidas'},
    'Explorar tabelas, CSVs e consultas SQL': {
      'en': 'Explore tables, CSVs and SQL queries',
      'es': 'Explorar tablas, CSVs y consultas SQL',
    },
    'Criar relatório': {'en': 'Create report', 'es': 'Crear informe'},
    'Montar relatório com abas e IA': {
      'en': 'Build tabbed reports with AI',
      'es': 'Crear informes con pestañas e IA',
    },
    'Criar dashboard': {'en': 'Create dashboard', 'es': 'Crear panel'},
    'Abrir Canvas para montar dashboard': {
      'en': 'Open Canvas to build a dashboard',
      'es': 'Abrir Lienzo para crear un panel',
    },
    'Fechar': {'en': 'Close', 'es': 'Cerrar'},
    'Fechar painel': {'en': 'Close panel', 'es': 'Cerrar panel'},
    'Página não encontrada': {'en': 'Page not found', 'es': 'Página no encontrada'},
    'Voltar ao Dashboard': {'en': 'Back to Dashboard', 'es': 'Volver al Panel'},
    'Nenhum resultado encontrado.': {'en': 'No results found.', 'es': 'No se encontraron resultados.'},
    'Gerar novos insights': {'en': 'Generate new insights', 'es': 'Generar nuevos insights'},

    // ── Settings ────────────────────────────────────────────────────────────
    'Preferências visuais, perfil autenticado e contexto de sessão': {
      'en': 'Visual preferences, authenticated profile and session context',
      'es': 'Preferencias visuales, perfil autenticado y contexto de sesión',
    },
    'Aparência e Tema': {'en': 'Appearance & Theme', 'es': 'Apariencia y Tema'},
    'Alterne entre modo claro, escuro ou automático do sistema': {
      'en': 'Switch between light, dark or system automatic mode',
      'es': 'Cambia entre modo claro, oscuro o automático del sistema',
    },
    'Claro': {'en': 'Light', 'es': 'Claro'},
    'Escuro': {'en': 'Dark', 'es': 'Oscuro'},
    'Sistema': {'en': 'System', 'es': 'Sistema'},
    'Idioma da Interface': {'en': 'Interface Language', 'es': 'Idioma de la Interfaz'},
    'Escolha o idioma exibido em todo o sistema': {
      'en': 'Choose the display language across the system',
      'es': 'Elige el idioma mostrado en todo el sistema',
    },
    'Perfil Autenticado': {'en': 'Authenticated Profile', 'es': 'Perfil Autenticado'},
    'Dados carregados pelo AuthRepository': {
      'en': 'Session data loaded from AuthRepository',
      'es': 'Datos de sesión cargados desde AuthRepository',
    },
    'Workspace ativo': {'en': 'Active workspace', 'es': 'Espacio activo'},
    'Encerrar sessão': {'en': 'Sign out', 'es': 'Cerrar sesión'},
    'Sair': {'en': 'Sign out', 'es': 'Salir'},

    // ── Auth / Login ────────────────────────────────────────────────────────
    'Entrar': {'en': 'Sign in', 'es': 'Iniciar sesión'},
    'Entrando...': {'en': 'Signing in...', 'es': 'Iniciando sesión...'},
    'Acessar plataforma': {'en': 'Access platform', 'es': 'Acceder a la plataforma'},
    'E-mail': {'en': 'Email', 'es': 'Correo electrónico'},
    'E-mail corporativo': {'en': 'Corporate email', 'es': 'Correo corporativo'},
    'E-mail do responsável': {'en': 'Owner email', 'es': 'Correo del responsable'},
    'Senha': {'en': 'Password', 'es': 'Contraseña'},
    'Mínimo de 6 caracteres': {'en': 'Minimum 6 characters', 'es': 'Mínimo 6 caracteres'},
    'Manter sessão ativa': {'en': 'Keep session active', 'es': 'Mantener sesión activa'},
    'Usar demo': {'en': 'Use demo', 'es': 'Usar demo'},
    'Acesse sua conta analítica': {
      'en': 'Sign in to your analytics account',
      'es': 'Accede a tu cuenta analítica',
    },
    'Entre com suas credenciais corporativas para': {
      'en': 'Enter your corporate credentials to',
      'es': 'Ingresa tus credenciales corporativas para',
    },
    'Bem-vindo de volta': {'en': 'Welcome back', 'es': 'Bienvenido de nuevo'},
    'Inteligência operacional para decisões em tempo real.': {
      'en': 'Operational intelligence for real-time decisions.',
      'es': 'Inteligencia operacional para decisiones en tiempo real.',
    },
    'Centralize métricas de produto, gerencie múltiplas contas': {
      'en': 'Centralize product metrics and manage multiple accounts',
      'es': 'Centraliza métricas de producto y gestiona múltiples cuentas',
    },
    'Template Frontend • Flutter + GoRouter + Theme System': {
      'en': 'Frontend Template • Flutter + GoRouter + Theme System',
      'es': 'Plantilla Frontend • Flutter + GoRouter + Sistema de Temas',
    },
    'Arquitetura MVVM': {'en': 'MVVM Architecture', 'es': 'Arquitectura MVVM'},
    'Multi-contas & RBAC': {'en': 'Multi-account & RBAC', 'es': 'Multicuentas y RBAC'},
    '99.98% de disponibilidade': {'en': '99.98% availability', 'es': '99.98% de disponibilidad'},
    '99.98% uptime de coleta': {'en': '99.98% ingestion uptime', 'es': '99.98% uptime de recolección'},

    // ── Common Actions & Labels ─────────────────────────────────────────────
    'Salvar': {'en': 'Save', 'es': 'Guardar'},
    'Cancelar': {'en': 'Cancel', 'es': 'Cancelar'},
    'Excluir': {'en': 'Delete', 'es': 'Eliminar'},
    'Deletar': {'en': 'Delete', 'es': 'Eliminar'},
    'Remover': {'en': 'Remove', 'es': 'Quitar'},
    'Editar': {'en': 'Edit', 'es': 'Editar'},
    'Renomear': {'en': 'Rename', 'es': 'Renombrar'},
    'Aplicar': {'en': 'Apply', 'es': 'Aplicar'},
    'Enviar': {'en': 'Send', 'es': 'Enviar'},
    'Limpar': {'en': 'Clear', 'es': 'Limpiar'},
    'Resetar': {'en': 'Reset', 'es': 'Restablecer'},
    'Atualizar': {'en': 'Refresh', 'es': 'Actualizar'},
    'Recarregar': {'en': 'Reload', 'es': 'Recargar'},
    'Executar': {'en': 'Run', 'es': 'Ejecutar'},
    'Exportar': {'en': 'Export', 'es': 'Exportar'},
    'Compartilhar': {'en': 'Share', 'es': 'Compartir'},
    'Conectar': {'en': 'Connect', 'es': 'Conectar'},
    'Desconectar': {'en': 'Disconnect', 'es': 'Desconectar'},
    'Anterior': {'en': 'Previous', 'es': 'Anterior'},
    'Próxima': {'en': 'Next', 'es': 'Siguiente'},
    'Carregando...': {'en': 'Loading...', 'es': 'Cargando...'},
    'Ações': {'en': 'Actions', 'es': 'Acciones'},
    'Detalhes': {'en': 'Details', 'es': 'Detalles'},
    'Ver detalhes': {'en': 'View details', 'es': 'Ver detalles'},
    'Nome': {'en': 'Name', 'es': 'Nombre'},
    'Novo nome': {'en': 'New name', 'es': 'Nuevo nombre'},
    'Nome completo': {'en': 'Full name', 'es': 'Nombre completo'},
    'Título': {'en': 'Title', 'es': 'Título'},
    'Descrição (opcional)': {'en': 'Description (optional)', 'es': 'Descripción (opcional)'},
    'Categoria': {'en': 'Category', 'es': 'Categoría'},
    'Código': {'en': 'Code', 'es': 'Código'},
    'Código (ex: BR, US)': {'en': 'Code (e.g. BR, US)', 'es': 'Código (ej: BR, US)'},
    'Status': {'en': 'Status', 'es': 'Estado'},
    'Todos': {'en': 'All', 'es': 'Todos'},
    'Ativo': {'en': 'Active', 'es': 'Activo'},
    'Ativos': {'en': 'Active', 'es': 'Activos'},
    'Somente ativos': {'en': 'Active only', 'es': 'Solo activos'},
    'Somente leitura': {'en': 'Read only', 'es': 'Solo lectura'},
    'Bloqueado': {'en': 'Blocked', 'es': 'Bloqueado'},
    'Bloquear': {'en': 'Block', 'es': 'Bloquear'},
    'Desbloquear': {'en': 'Unblock', 'es': 'Desbloquear'},
    'Suspensos': {'en': 'Suspended', 'es': 'Suspendidos'},
    'Convidados': {'en': 'Invited', 'es': 'Invitados'},
    'Total': {'en': 'Total', 'es': 'Total'},
    'Geral': {'en': 'General', 'es': 'General'},
    'Lista': {'en': 'List', 'es': 'Lista'},
    'Cards': {'en': 'Cards', 'es': 'Tarjetas'},
    'Tabela': {'en': 'Table', 'es': 'Tabla'},
    'Origem': {'en': 'Source', 'es': 'Origen'},
    'Ícone': {'en': 'Icon', 'es': 'Icono'},
    'Número': {'en': 'Number', 'es': 'Número'},
    'Percentual (%)': {'en': 'Percentage (%)', 'es': 'Porcentaje (%)'},
    'Formatação': {'en': 'Formatting', 'es': 'Formato'},
    'Observações': {'en': 'Notes', 'es': 'Observaciones'},
    'Nenhuma opção disponível.': {'en': 'No options available.', 'es': 'No hay opciones disponibles.'},

    // ── Users & Accounts & Admin ────────────────────────────────────────────
    'Gestão de Usuários': {'en': 'User Management', 'es': 'Gestión de Usuarios'},
    'Gerencie membros, papéis de acesso (RBAC) e status das contas': {
      'en': 'Manage members, access roles (RBAC) and account statuses',
      'es': 'Gestiona miembros, roles de acceso (RBAC) y estados de cuentas',
    },
    'Convidar usuário': {'en': 'Invite user', 'es': 'Invitar usuario'},
    'Convidar novo usuário': {'en': 'Invite new user', 'es': 'Invitar nuevo usuario'},
    'Enviar convite': {'en': 'Send invite', 'es': 'Enviar invitación'},
    'Revisar usuários': {'en': 'Review users', 'es': 'Revisar usuarios'},
    'Voltar para Usuários': {'en': 'Back to Users', 'es': 'Volver a Usuarios'},
    'Usuário': {'en': 'User', 'es': 'Usuario'},
    'Usuário não encontrado': {'en': 'User not found', 'es': 'Usuario no encontrado'},
    'Nenhum usuário encontrado': {'en': 'No users found', 'es': 'No se encontraron usuarios'},
    'Erro ao carregar usuários': {'en': 'Error loading users', 'es': 'Error al cargar usuarios'},
    'Buscar por nome, e-mail ou conta...': {
      'en': 'Search by name, email or account...',
      'es': 'Buscar por nombre, correo o cuenta...',
    },
    'Ajuste os filtros ou limpe a busca para visualizar toda a equipe.': {
      'en': 'Adjust filters or clear the search to view the whole team.',
      'es': 'Ajusta los filtros o limpia la búsqueda para ver a todo el equipo.',
    },
    'Papel': {'en': 'Role', 'es': 'Rol'},
    'Papel (RBAC)': {'en': 'Role (RBAC)', 'es': 'Rol (RBAC)'},
    'Papel atribuído': {'en': 'Assigned role', 'es': 'Rol asignado'},
    'Todos os papéis': {'en': 'All roles', 'es': 'Todos los roles'},
    'Permissões': {'en': 'Permissions', 'es': 'Permisos'},
    'Permissões e Acesso': {'en': 'Permissions & Access', 'es': 'Permisos y Acceso'},
    'Altere o nível de permissão ou o status da conta': {
      'en': 'Change permission level or account status',
      'es': 'Cambia el nivel de permiso o el estado de la cuenta',
    },
    'Perfil': {'en': 'Profile', 'es': 'Perfil'},
    'Perfil de acesso': {'en': 'Access profile', 'es': 'Perfil de acceso'},
    'Perfil e módulos': {'en': 'Profile & modules', 'es': 'Perfil y módulos'},
    'Administrador': {'en': 'Administrator', 'es': 'Administrador'},
    'Analista': {'en': 'Analyst', 'es': 'Analista'},
    'Analista de Dados': {'en': 'Data Analyst', 'es': 'Analista de Datos'},
    'Visualizador': {'en': 'Viewer', 'es': 'Visualizador'},
    'Último Login': {'en': 'Last Login', 'es': 'Último Inicio de Sesión'},
    'Último acesso': {'en': 'Last access', 'es': 'Último acceso'},
    'Contas e Workspaces': {'en': 'Accounts & Workspaces', 'es': 'Cuentas y Espacios'},
    'Administre organizações, planos, consumo de eventos e contexto ativo': {
      'en': 'Manage organizations, plans, event consumption and active context',
      'es': 'Administra organizaciones, planes, consumo de eventos y contexto activo',
    },
    'Conta': {'en': 'Account', 'es': 'Cuenta'},
    'Nova conta': {'en': 'New account', 'es': 'Nueva cuenta'},
    'Nova conta / workspace': {'en': 'New account / workspace', 'es': 'Nueva cuenta / espacio'},
    'Criar conta': {'en': 'Create account', 'es': 'Crear cuenta'},
    'Conta não encontrada': {'en': 'Account not found', 'es': 'Cuenta no encontrada'},
    'Nenhuma conta encontrada': {'en': 'No accounts found', 'es': 'No se encontraron cuentas'},
    'Erro ao carregar contas': {'en': 'Error loading accounts', 'es': 'Error al cargar cuentas'},
    'Filtrar contas por nome ou responsável...': {
      'en': 'Filter accounts by name or owner...',
      'es': 'Filtrar cuentas por nombre o responsable...',
    },
    'Nenhuma organização corresponde ao filtro atual.': {
      'en': 'No organization matches the current filter.',
      'es': 'Ninguna organización coincide con el filtro actual.',
    },
    'Voltar para Contas': {'en': 'Back to Accounts', 'es': 'Volver a Cuentas'},
    'Nome da organização': {'en': 'Organization name', 'es': 'Nombre de la organización'},
    'Assinatura e Limites': {'en': 'Subscription & Limits', 'es': 'Suscripción y Límites'},
    'Plano': {'en': 'Plan', 'es': 'Plan'},
    'Cota mensal de eventos': {'en': 'Monthly event quota', 'es': 'Cuota mensual de eventos'},
    'Região dos dados': {'en': 'Data region', 'es': 'Región de datos'},
    'Visualizar Dashboard desta conta': {
      'en': 'View Dashboard for this account',
      'es': 'Ver Panel de esta cuenta',
    },
    'Administração & Acessos': {'en': 'Administration & Access', 'es': 'Administración y Accesos'},
    'Novo Registro': {'en': 'New Record', 'es': 'Nuevo Registro'},
    'País': {'en': 'Country', 'es': 'País'},
    'Agência': {'en': 'Agency', 'es': 'Agencia'},
    'Nome da Agência': {'en': 'Agency Name', 'es': 'Nombre de la Agencia'},
    'Nome do Cliente': {'en': 'Client Name', 'es': 'Nombre del Cliente'},
    'Cliente (Workspace)': {'en': 'Client (Workspace)', 'es': 'Cliente (Espacio)'},
    'Buscar por nome, código, e-mail, agência ou país...': {
      'en': 'Search by name, code, email, agency or country...',
      'es': 'Buscar por nombre, código, correo, agencia o país...',
    },
    'Apenas usuários Admin podem cadastrar ou editar.': {
      'en': 'Only Admin users can create or edit.',
      'es': 'Solo los usuarios Admin pueden crear o editar.',
    },
    'Modo somente leitura: apenas usuários Admin podem cadastrar ou editar objetos.': {
      'en': 'Read-only mode: only Admin users can create or edit objects.',
      'es': 'Modo solo lectura: solo los usuarios Admin pueden crear o editar objetos.',
    },

    // ── Audit & Server Monitor ──────────────────────────────────────────────
    'Auditoria da Plataforma': {'en': 'Platform Audit', 'es': 'Auditoría de la Plataforma'},
    'Auditoria e Governança': {'en': 'Audit & Governance', 'es': 'Auditoría y Gobernanza'},
    'Acesso restrito a Administradores': {
      'en': 'Access restricted to Administrators',
      'es': 'Acceso restringido a Administradores',
    },
    'Apenas usuários com perfil Admin podem visualizar o painel de auditoria.': {
      'en': 'Only Admin users can view the audit dashboard.',
      'es': 'Solo los usuarios con perfil Admin pueden ver el panel de auditoría.',
    },
    'Total de Usuários': {'en': 'Total Users', 'es': 'Total de Usuarios'},
    'Total de Dashboards': {'en': 'Total Dashboards', 'es': 'Total de Paneles'},
    'Erros SQL / Visual / Maliciosas': {
      'en': 'SQL / Visual / Malicious Errors',
      'es': 'Errores SQL / Visual / Maliciosos',
    },
    'Selecione um usuário na tabela para ver todas as suas ações e estatísticas.': {
      'en': 'Select a user in the table to view all their actions and statistics.',
      'es': 'Selecciona un usuario en la tabla para ver todas sus acciones y estadísticas.',
    },
    'Monitor de Recursos do Servidor': {
      'en': 'Server Resource Monitor',
      'es': 'Monitor de Recursos del Servidor',
    },
    'Monitor do Servidor': {'en': 'Server Monitor', 'es': 'Monitor del Servidor'},
    'Uso de CPU/RAM/Disco, logs em tempo real, controle de tokens LLM e bloqueio de IPs.': {
      'en': 'CPU/RAM/Disk usage, real-time logs, LLM token control and IP blocking.',
      'es': 'Uso de CPU/RAM/Disco, registros en tiempo real, control de tokens LLM y bloqueo de IPs.',
    },
    'Uso de Recursos (%)': {'en': 'Resource Usage (%)', 'es': 'Uso de Recursos (%)'},
    'Memória RAM': {'en': 'RAM Memory', 'es': 'Memoria RAM'},
    'Disco': {'en': 'Disk', 'es': 'Disco'},
    'Controle de Tokens do LLM': {'en': 'LLM Token Control', 'es': 'Control de Tokens del LLM'},
    'Bloqueio de IPs': {'en': 'IP Blocking', 'es': 'Bloqueo de IPs'},
    'Logs de Requisições em Tempo Real': {
      'en': 'Real-Time Request Logs',
      'es': 'Registros de Solicitudes en Tiempo Real',
    },
    'Nenhuma requisição recente.': {'en': 'No recent requests.', 'es': 'No hay solicitudes recientes.'},
    'Hard Reset de Emergência': {'en': 'Emergency Hard Reset', 'es': 'Reinicio Forzado de Emergencia'},
    'Executar Hard Reset': {'en': 'Run Hard Reset', 'es': 'Ejecutar Reinicio Forzado'},
    'Hard reset executado com sucesso.': {
      'en': 'Hard reset completed successfully.',
      'es': 'Reinicio forzado ejecutado con éxito.',
    },
    'Isso limpará sessões temporárias, logs em memória e resetará o limite de tokens para 1024. Deseja continuar?': {
      'en': 'This will clear temporary sessions, in-memory logs and reset the token limit to 1024. Continue?',
      'es': 'Esto limpiará sesiones temporales, registros en memoria y restablecerá el límite de tokens a 1024. ¿Deseas continuar?',
    },

    // ── Data Lake, SQL Editor, Live WS, AI Chat, Visual AI ──────────────────
    'Data Lake Explorer (DuckDB)': {
      'en': 'Data Lake Explorer (DuckDB)',
      'es': 'Explorador Data Lake (DuckDB)',
    },
    'Consulte os dados do analytics_fastapi em múltiplas abas ou carregue seu próprio CSV.': {
      'en': 'Query analytics_fastapi data in multiple tabs or upload your own CSV.',
      'es': 'Consulta datos de analytics_fastapi en múltiples pestañas o carga tu propio CSV.',
    },
    'Tabelas DuckDB': {'en': 'DuckDB Tables', 'es': 'Tablas DuckDB'},
    'Bancos de Dados': {'en': 'Databases', 'es': 'Bases de Datos'},
    'Base de dados': {'en': 'Database', 'es': 'Base de datos'},
    'Atualizar Tabelas': {'en': 'Refresh Tables', 'es': 'Actualizar Tablas'},
    'Buscar tabela ou coluna...': {
      'en': 'Search table or column...',
      'es': 'Buscar tabla o columna...',
    },
    'Nenhuma tabela carregada.': {'en': 'No table loaded.', 'es': 'Ninguna tabla cargada.'},
    'Nenhuma tabela encontrada.': {'en': 'No tables found.', 'es': 'No se encontraron tablas.'},
    'Consultar tabela': {'en': 'Query table', 'es': 'Consultar tabla'},
    'Opções da tabela CSV': {'en': 'CSV table options', 'es': 'Opciones de tabla CSV'},
    'Renomear tabela CSV': {'en': 'Rename CSV table', 'es': 'Renombrar tabla CSV'},
    'Nova Aba': {'en': 'New Tab', 'es': 'Nueva Pestaña'},
    'Nova aba': {'en': 'New tab', 'es': 'Nueva pestaña'},
    'Adicionar aba': {'en': 'Add tab', 'es': 'Agregar pestaña'},
    'Editar Aba': {'en': 'Edit Tab', 'es': 'Editar Pestaña'},
    'Renomear aba': {'en': 'Rename tab', 'es': 'Renombrar pestaña'},
    'Nome da aba': {'en': 'Tab name', 'es': 'Nombre de la pestaña'},
    'Clique duas vezes para renomear': {
      'en': 'Double-click to rename',
      'es': 'Haz doble clic para renombrar',
    },
    'Salvar Consulta': {'en': 'Save Query', 'es': 'Guardar Consulta'},
    'Salvar Consulta no Workspace': {
      'en': 'Save Query to Workspace',
      'es': 'Guardar Consulta en el Espacio',
    },
    'Nome da consulta': {'en': 'Query name', 'es': 'Nombre de la consulta'},
    'Nenhuma consulta salva.': {'en': 'No saved queries.', 'es': 'No hay consultas guardadas.'},
    'Execute uma consulta SQL para visualizar os dados.': {
      'en': 'Run a SQL query to visualize the data.',
      'es': 'Ejecuta una consulta SQL para visualizar los datos.',
    },
    'Digite uma consulta SQL para executar.': {
      'en': 'Type a SQL query to run.',
      'es': 'Escribe una consulta SQL para ejecutar.',
    },
    'Editor SQL multitab com CodeMirror 6 e visualização Perspective.': {
      'en': 'Multi-tab SQL editor with CodeMirror 6 and Perspective visualization.',
      'es': 'Editor SQL multipestaña con CodeMirror 6 y visualización Perspective.',
    },
    'Pedir SQL à IA (ex: top 10 programas por preço)...': {
      'en': 'Ask AI for SQL (e.g. top 10 items by price)...',
      'es': 'Pedir SQL a la IA (ej: top 10 ítems por precio)...',
    },
    'Ver SQL': {'en': 'View SQL', 'es': 'Ver SQL'},
    'IA SQL': {'en': 'AI SQL', 'es': 'IA SQL'},
    'Perspective Live (WebSocket)': {
      'en': 'Perspective Live (WebSocket)',
      'es': 'Perspective en Vivo (WebSocket)',
    },
    'Consulta SQL via WebSocket': {
      'en': 'SQL Query via WebSocket',
      'es': 'Consulta SQL vía WebSocket',
    },
    'Conectar ao Backend Django (JWT)': {
      'en': 'Connect to Django Backend (JWT)',
      'es': 'Conectar al Backend Django (JWT)',
    },
    'Conectar JWT': {'en': 'Connect JWT', 'es': 'Conectar JWT'},
    'Conecte-se e envie uma consulta para visualizar os dados.': {
      'en': 'Connect and run a query to visualize the data.',
      'es': 'Conéctate y envía una consulta para visualizar los datos.',
    },
    'Tempo real': {'en': 'Real time', 'es': 'Tiempo real'},
    'Conversas': {'en': 'Conversations', 'es': 'Conversaciones'},
    'Nova conversa': {'en': 'New conversation', 'es': 'Nueva conversación'},
    'Nenhuma conversa salva.': {'en': 'No saved conversations.', 'es': 'No hay conversaciones guardadas.'},
    'Faça perguntas em linguagem natural sobre as tabelas do DuckDB.': {
      'en': 'Ask natural-language questions about your DuckDB tables.',
      'es': 'Haz preguntas en lenguaje natural sobre tus tablas de DuckDB.',
    },
    'Pergunte algo sobre os dados...': {
      'en': 'Ask something about the data...',
      'es': 'Pregunta algo sobre los datos...',
    },
    'Assistente IA': {'en': 'AI Assistant', 'es': 'Asistente IA'},
    'Gemma está pensando...': {'en': 'AI is thinking...', 'es': 'La IA está pensando...'},
    'Análise Visual (Perspective + IA)': {
      'en': 'Visual Analytics (Perspective + AI)',
      'es': 'Análisis Visual (Perspective + IA)',
    },
    'Explore os dados no grid e peça pivots ou gráficos ao assistente ao lado.': {
      'en': 'Explore data in the grid and ask the assistant for pivots or charts.',
      'es': 'Explora los datos en la tabla y pide pivotes o gráficos al asistente.',
    },
    'Salvar Visual': {'en': 'Save Visual', 'es': 'Guardar Visual'},
    'Salvar Visual no Workspace': {
      'en': 'Save Visual to Workspace',
      'es': 'Guardar Visual en el Espacio',
    },
    'Nome do visual': {'en': 'Visual name', 'es': 'Nombre del visual'},

    // ── Reports & Dashboards & Canvas ───────────────────────────────────────
    'Construtor de Relatórios': {'en': 'Report Builder', 'es': 'Constructor de Informes'},
    'Monte abas com Perspective + IA (duplo clique para renomear) e salve o conjunto.': {
      'en': 'Build tabs with Perspective + AI (double-click to rename) and save the report.',
      'es': 'Crea pestañas con Perspective + IA (doble clic para renombrar) y guarda el conjunto.',
    },
    'Relatórios:': {'en': 'Reports:', 'es': 'Informes:'},
    'Nome do relatório': {'en': 'Report name', 'es': 'Nombre del informe'},
    'Nenhum relatório salvo.': {'en': 'No saved reports.', 'es': 'No hay informes guardados.'},
    'Nenhum relatório.': {'en': 'No reports.', 'es': 'Sin informes.'},
    'Atualizar relatórios': {'en': 'Refresh reports', 'es': 'Actualizar informes'},
    'Exportar Relatório': {'en': 'Export Report', 'es': 'Exportar Informe'},
    'Exportações': {'en': 'Exports', 'es': 'Exportaciones'},
    'Relatórios por Cliente (Retail Price)': {
      'en': 'Client Reports (Retail Price)',
      'es': 'Informes por Cliente (Retail Price)',
    },
    'Selecione um cliente cadastrado no workspace para visualizar métricas e evolução.': {
      'en': 'Select a workspace client to view metrics and trends.',
      'es': 'Selecciona un cliente del espacio para ver métricas y evolución.',
    },
    'Conecte-se e selecione um cliente para visualizar o relatório.': {
      'en': 'Connect and select a client to view the report.',
      'es': 'Conéctate y selecciona un cliente para ver el informe.',
    },
    'Dashboard Canvas (SliverDashboard)': {
      'en': 'Dashboard Canvas (SliverDashboard)',
      'es': 'Lienzo de Paneles (SliverDashboard)',
    },
    'Arraste as abas dos relatórios à esquerda para montar e redimensionar cards no dashboard.': {
      'en': 'Drag report tabs from the left to build and resize dashboard cards.',
      'es': 'Arrastra pestañas de informes desde la izquierda para crear y redimensionar tarjetas.',
    },
    'Arraste uma aba da esquerda para cá.': {
      'en': 'Drag a tab from the left here.',
      'es': 'Arrastra una pestaña desde la izquierda aquí.',
    },
    'Salvar Dashboard': {'en': 'Save Dashboard', 'es': 'Guardar Panel'},
    'Nome do dashboard': {'en': 'Dashboard name', 'es': 'Nombre del panel'},
    'Adicionar KPI': {'en': 'Add KPI', 'es': 'Agregar KPI'},
    'Novo KPI': {'en': 'New KPI', 'es': 'Nuevo KPI'},
    'Configurar KPI': {'en': 'Configure KPI', 'es': 'Configurar KPI'},
    'Adicionar Multi-Tab': {'en': 'Add Multi-Tab', 'es': 'Agregar Multipestaña'},
    'Modo Edição / Resize': {'en': 'Edit / Resize Mode', 'es': 'Modo Edición / Redimensionar'},
    'Dashboard compartilhado!': {'en': 'Dashboard shared!', 'es': '¡Panel compartido!'},
    'Permitir edição': {'en': 'Allow editing', 'es': 'Permitir edición'},
    'Aplicado apenas se o perfil do usuário permitir.': {
      'en': 'Applied only if the user role allows it.',
      'es': 'Aplicado solo si el perfil del usuario lo permite.',
    },
    'Dashboards salvos no Canvas com paginação e infinite scroll.': {
      'en': 'Saved Canvas dashboards with pagination and infinite scroll.',
      'es': 'Paneles guardados en el Lienzo con paginación y scroll infinito.',
    },
    'Buscar dashboard por nome ou descrição...': {
      'en': 'Search dashboard by name or description...',
      'es': 'Buscar panel por nombre o descripción...',
    },
    'Nenhum dashboard encontrado.': {'en': 'No dashboards found.', 'es': 'No se encontraron paneles.'},
    'Nenhum card neste dashboard.': {'en': 'No cards in this dashboard.', 'es': 'No hay tarjetas en este panel.'},
    'Falha ao carregar dashboard': {'en': 'Failed to load dashboard', 'es': 'Error al cargar el panel'},
    'Voltar para Meus Dashboards': {'en': 'Back to My Dashboards', 'es': 'Volver a Mis Paneles'},
    'Ver Dashboard Completo': {'en': 'View Full Dashboard', 'es': 'Ver Panel Completo'},
    'Visão Geral Analítica': {'en': 'Analytics Overview', 'es': 'Resumen Analítico'},
    'Tendência de Tráfego e Retenção': {'en': 'Traffic & Retention Trend', 'es': 'Tendencia de Tráfico y Retención'},
    'Sessões e usuários recorrentes ao longo do período': {
      'en': 'Sessions and returning users over the period',
      'es': 'Sesiones y usuarios recurrentes durante el período',
    },
    'Sessões totais (K)': {'en': 'Total sessions (K)', 'es': 'Sesiones totales (K)'},
    'Usuários recorrentes (K)': {'en': 'Returning users (K)', 'es': 'Usuarios recurrentes (K)'},
    'Aquisição por Canal': {'en': 'Acquisition by Channel', 'es': 'Adquisición por Canal'},
    'Participação de sessões e taxa de conversão': {
      'en': 'Session share and conversion rate',
      'es': 'Participación de sesiones y tasa de conversión',
    },
    'Principais Eventos Rastreados': {'en': 'Top Tracked Events', 'es': 'Principales Eventos Rastreados'},
    'Volume processado, latência média e taxa de conclusão': {
      'en': 'Processed volume, average latency and completion rate',
      'es': 'Volumen procesado, latencia media y tasa de finalización',
    },
    'Pipeline de Eventos': {'en': 'Event Pipeline', 'es': 'Pipeline de Eventos'},
    'Ingestão SDK Web': {'en': 'Web SDK Ingestion', 'es': 'Ingesta SDK Web'},
    'Operacional • latência média 49ms': {
      'en': 'Operational • avg latency 49ms',
      'es': 'Operativo • latencia media 49ms',
    },
    'Conversão': {'en': 'Conversion', 'es': 'Conversión'},
    'Evento': {'en': 'Event', 'es': 'Evento'},
    'Volume': {'en': 'Volume', 'es': 'Volumen'},
    'Latência': {'en': 'Latency', 'es': 'Latencia'},
    'Faturamento': {'en': 'Revenue', 'es': 'Facturación'},
    'Vendas': {'en': 'Sales', 'es': 'Ventas'},
    'Mídia': {'en': 'Media', 'es': 'Medios'},
    'Tipo de gráfico': {'en': 'Chart type', 'es': 'Tipo de gráfico'},
    'Linha': {'en': 'Line', 'es': 'Línea'},
    'Barra': {'en': 'Bar', 'es': 'Barra'},
    'Barra Empilhada': {'en': 'Stacked Bar', 'es': 'Barra Apilada'},
    'Gráfico Barras': {'en': 'Bar Chart', 'es': 'Gráfico de Barras'},
    'Tabela / Consulta': {'en': 'Table / Query', 'es': 'Tabla / Consulta'},
    'Coluna de métrica (vazio = auto)': {
      'en': 'Metric column (empty = auto)',
      'es': 'Columna de métrica (vacío = auto)',
    },

    // ── Forms Demo ──────────────────────────────────────────────────────────
    'Formulários Dinâmicos': {'en': 'Dynamic Forms', 'es': 'Formularios Dinámicos'},
    'Exemplo de DynamicForm e DynamicStepperForm com validações.': {
      'en': 'DynamicForm and DynamicStepperForm example with validations.',
      'es': 'Ejemplo de DynamicForm y DynamicStepperForm con validaciones.',
    },
    'Formulário': {'en': 'Form', 'es': 'Formulario'},
    'Formulário validado e enviado!': {
      'en': 'Form validated and submitted!',
      'es': '¡Formulario validado y enviado!',
    },
    'Dados Pessoais': {'en': 'Personal Info', 'es': 'Datos Personales'},
    'Identificação e contato': {'en': 'Identification & contact', 'es': 'Identificación y contacto'},
    'Dados enviados': {'en': 'Submitted data', 'es': 'Datos enviados'},
    'Idade': {'en': 'Age', 'es': 'Edad'},
    'Data de início': {'en': 'Start date', 'es': 'Fecha de inicio'},
    'Módulos': {'en': 'Modules', 'es': 'Módulos'},
    'Módulos habilitados': {'en': 'Enabled modules', 'es': 'Módulos habilitados'},
    'Ativar notificações': {'en': 'Enable notifications', 'es': 'Activar notificaciones'},
    'Receber alertas por e-mail': {'en': 'Receive email alerts', 'es': 'Recibir alertas por correo'},
    'Confirmação': {'en': 'Confirmation', 'es': 'Confirmación'},
    'Vigência e aceite': {'en': 'Term & acceptance', 'es': 'Vigencia y aceptación'},
    'Aceito os termos de uso': {'en': 'I accept the terms of use', 'es': 'Acepto los términos de uso'},
    'Confirmo os dados informados': {
      'en': 'I confirm the provided information',
      'es': 'Confirmo los datos informados',
    },

    // ── Statistical Lab ─────────────────────────────────────────────────────
    'Laboratório Estatístico': {'en': 'Statistical Lab', 'es': 'Laboratorio Estadístico'},
    'Regressões SARIMA/SARIMAX, PCA, Correlação e KDE/PDF com persistência em tabela DuckDB e exploração no Perspective.': {
      'en':
          'SARIMA/SARIMAX regressions, PCA, Correlation and KDE/PDF with DuckDB table persistence and Perspective exploration.',
      'es':
          'Regresiones SARIMA/SARIMAX, PCA, Correlación y KDE/PDF con persistencia en tabla DuckDB y exploración en Perspective.',
    },
    'Recarregar tabelas e análises': {
      'en': 'Reload tables and analyses',
      'es': 'Recargar tablas y análisis',
    },
    'Análises Salvas': {'en': 'Saved Analyses', 'es': 'Análisis Guardados'},
    'Tipo de Análise': {'en': 'Analysis Type', 'es': 'Tipo de Análisis'},
    'SARIMA / SARIMAX (Séries Temporais)': {
      'en': 'SARIMA / SARIMAX (Time Series)',
      'es': 'SARIMA / SARIMAX (Series Temporales)',
    },
    'PCA (Componentes Principais)': {
      'en': 'PCA (Principal Components)',
      'es': 'PCA (Componentes Principales)',
    },
    'Correlação (Matriz de Pearson)': {
      'en': 'Correlation (Pearson Matrix)',
      'es': 'Correlación (Matriz de Pearson)',
    },
    'KDE & PDF (Densidade)': {'en': 'KDE & PDF (Density)', 'es': 'KDE y PDF (Densidad)'},
    'Tabela Base (DuckDB)': {'en': 'Source Table (DuckDB)', 'es': 'Tabla Base (DuckDB)'},
    'Coluna Alvo (Y)': {'en': 'Target Column (Y)', 'es': 'Columna Objetivo (Y)'},
    'Coluna Numérica': {'en': 'Numeric Column', 'es': 'Columna Numérica'},
    'Ordenar por (Opcional)': {'en': 'Order by (Optional)', 'es': 'Ordenar por (Opcional)'},
    '(Ordem natural)': {'en': '(Natural order)', 'es': '(Orden natural)'},
    'Sazonal (s)': {'en': 'Seasonal (s)', 'es': 'Estacional (s)'},
    'Componentes (n)': {'en': 'Components (n)', 'es': 'Componentes (n)'},
    'Pontos Grid': {'en': 'Grid Points', 'es': 'Puntos de Grilla'},
    'Variáveis Exógenas (X) — opcional para SARIMAX:': {
      'en': 'Exogenous Variables (X) — optional for SARIMAX:',
      'es': 'Variables Exógenas (X) — opcional para SARIMAX:',
    },
    'Colunas Numéricas para Análise (mínimo 2):': {
      'en': 'Numeric Columns for Analysis (min 2):',
      'es': 'Columnas Numéricas para Análisis (mínimo 2):',
    },
    'Colunas Descritivas no Resultado (opcional — apenas exibição, não entram no cálculo):': {
      'en':
          'Descriptive Columns in Result (optional — display only, excluded from calculation):',
      'es':
          'Columnas Descriptivas en el Resultado (opcional — solo visualización, no entran en el cálculo):',
    },
    'Salvar resultado no banco': {
      'en': 'Save result to database',
      'es': 'Guardar resultado en la base de datos',
    },
    'Nome da Análise': {'en': 'Analysis Name', 'es': 'Nombre del Análisis'},
    'Tabela DuckDB (stat_*)': {'en': 'DuckDB Table (stat_*)', 'es': 'Tabla DuckDB (stat_*)'},
    'Executar Análise': {'en': 'Run Analysis', 'es': 'Ejecutar Análisis'},
    'Calculando...': {'en': 'Computing...', 'es': 'Calculando...'},
    'Tabela salva': {'en': 'Saved table', 'es': 'Tabla guardada'},
    'Linhas': {'en': 'Rows', 'es': 'Filas'},
    'Configure os parâmetros acima e clique em "Executar Análise" para visualizar no Perspective.': {
      'en':
          'Configure the parameters above and click "Run Analysis" to explore in Perspective.',
      'es':
          'Configura los parámetros arriba y haz clic en "Ejecutar Análisis" para explorar en Perspective.',
    },

    // ── Inflation Builder ───────────────────────────────────────────────────
    'Cálculo de Inflação (YtD, YoY e MoM)': {
      'en': 'Inflation Calculation (YtD, YoY & MoM)',
      'es': 'Cálculo de Inflación (YtD, YoY y MoM)',
    },
    'Configure a tabela, colunas de match, ano/mês, métrica e estratégia de missing data para gerar a Materialized View.': {
      'en':
          'Configure the table, match columns, year/month, metric and missing-data strategy to build the Materialized View.',
      'es':
          'Configura la tabla, columnas de match, año/mes, métrica y estrategia de datos faltantes para generar la Vista Materializada.',
    },
    'Configure os parâmetros acima e clique em "Gerar Materialized View" para visualizar o resultado.': {
      'en':
          'Configure the parameters above and click "Build Materialized View" to view the result.',
      'es':
          'Configura los parámetros arriba y haz clic en "Generar Vista Materializada" para ver el resultado.',
    },
    'Gerar Materialized View': {'en': 'Build Materialized View', 'es': 'Generar Vista Materializada'},
    'Tabela de origem': {'en': 'Source table', 'es': 'Tabla de origen'},
    'Coluna Ano': {'en': 'Year Column', 'es': 'Columna Año'},
    'Coluna Mês': {'en': 'Month Column', 'es': 'Columna Mes'},
    'Coluna Métrica': {'en': 'Metric Column', 'es': 'Columna Métrica'},
    'Coluna de Ano': {'en': 'Year Column', 'es': 'Columna de Año'},
    'Coluna de Mês': {'en': 'Month Column', 'es': 'Columna de Mes'},
    'Coluna de Métrica': {'en': 'Metric Column', 'es': 'Columna de Métrica'},
    'Agregação': {'en': 'Aggregation', 'es': 'Agregación'},
    'Missing Data': {'en': 'Missing Data', 'es': 'Datos Faltantes'},
    'Ignorar lacunas (NULL)': {'en': 'Ignore gaps (NULL)', 'es': 'Ignorar huecos (NULL)'},
    'Forward-Fill (último valor)': {'en': 'Forward-Fill (last value)', 'es': 'Forward-Fill (último valor)'},
    'Preencher com 0': {'en': 'Fill with 0', 'es': 'Rellenar con 0'},
    'Ano Âncora YtD': {'en': 'YtD Anchor Year', 'es': 'Año Ancla YtD'},
    'Mês Âncora YtD': {'en': 'YtD Anchor Month', 'es': 'Mes Ancla YtD'},
    'Auto (YoY)': {'en': 'Auto (YoY)', 'es': 'Auto (YoY)'},
    'Nome da Materialized View': {
      'en': 'Materialized View Name',
      'es': 'Nombre de la Vista Materializada',
    },
    'Colunas de Métrica (selecione 1 ou mais):': {
      'en': 'Metric Columns (select 1 or more):',
      'es': 'Columnas de Métrica (seleccione 1 o más):',
    },
    'Colunas de Match do Item:': {
      'en': 'Item Match Columns:',
      'es': 'Columnas de Match del Ítem:',
    },
    'Colunas Descritivas no Resultado (opcional — não altera o match):': {
      'en': 'Descriptive Columns in Result (optional — does not alter match):',
      'es': 'Columnas Descriptivas en el Resultado (opcional — no altera el match):',
    },

    // ── Common & Missing Core Keys ──────────────────────────────────────────
    '(Nenhum)': {'en': '(None)', 'es': '(Ninguno)'},
    'Abrir': {'en': 'Open', 'es': 'Abrir'},
    'Abrir Consulta': {'en': 'Open Query', 'es': 'Abrir Consulta'},
    'Abrir Pasta': {'en': 'Open Folder', 'es': 'Abrir Carpeta'},
    'Abrir Recurso': {'en': 'Open Resource', 'es': 'Abrir Recurso'},
    'Abrir do Repositório': {'en': 'Open from Repository', 'es': 'Abrir desde Repositorio'},
    'Admin': {'en': 'Admin', 'es': 'Admin'},
    'Análises': {'en': 'Analyses', 'es': 'Análisis'},
    'Auditoria & Segurança': {'en': 'Audit & Security', 'es': 'Auditoría y Seguridad'},
    'Cadastrar': {'en': 'Register', 'es': 'Registrar'},
    'Carregar': {'en': 'Load', 'es': 'Cargar'},
    'Copiar': {'en': 'Copy', 'es': 'Copiar'},
    'Criar': {'en': 'Create', 'es': 'Crear'},
    'Dashboards': {'en': 'Dashboards', 'es': 'Paneles'},
    'Favoritos': {'en': 'Favorites', 'es': 'Favoritos'},
    'Favoritar': {'en': 'Add to favorites', 'es': 'Añadir a favoritos'},
    'Remover dos favoritos': {
      'en': 'Remove from favorites',
      'es': 'Quitar de favoritos',
    },
    'Descrição': {'en': 'Description', 'es': 'Descripción'},
    'Destino': {'en': 'Destination', 'es': 'Destino'},
    'Dividido': {'en': 'Split', 'es': 'Dividido'},
    'Documentação': {'en': 'Documentation', 'es': 'Documentación'},
    'Erro': {'en': 'Error', 'es': 'Error'},
    'Executando...': {'en': 'Running...', 'es': 'Ejecutando...'},
    'Filtrar...': {'en': 'Filter...', 'es': 'Filtrar...'},
    'Grade': {'en': 'Grid', 'es': 'Cuadrícula'},
    'Início': {'en': 'Home', 'es': 'Inicio'},
    'Início (Raiz)': {'en': 'Home (Root)', 'es': 'Inicio (Raíz)'},
    'Mover': {'en': 'Move', 'es': 'Mover'},
    'Mover para...': {'en': 'Move to...', 'es': 'Mover a...'},
    'Nenhuma documentação informada.': {
      'en': 'No documentation provided.',
      'es': 'No se proporcionó documentación.',
    },
    'Nova': {'en': 'New', 'es': 'Nueva'},
    'Pasta': {'en': 'Folder', 'es': 'Carpeta'},
    'Pasta acima': {'en': 'Up one folder', 'es': 'Carpeta superior'},
    'Pessoal': {'en': 'Personal', 'es': 'Personal'},
    'Próximo': {'en': 'Next', 'es': 'Siguiente'},
    'Concluir': {'en': 'Finish', 'es': 'Finalizar'},
    'Salvar Alterações': {'en': 'Save Changes', 'es': 'Guardar Cambios'},
    'Salvar Aqui': {'en': 'Save Here', 'es': 'Guardar Aquí'},
    'Salvar Consulta no Repositório': {
      'en': 'Save Query to Repository',
      'es': 'Guardar Consulta en el Repositorio',
    },
    'Salvar Visual no Repositório': {
      'en': 'Save Visual to Repository',
      'es': 'Guardar Visualización en el Repositorio',
    },
    'Abrir Visual': {'en': 'Open Visual', 'es': 'Abrir Visual'},
    'Adicionar Visual': {'en': 'Add Visual', 'es': 'Agregar Visual'},
    'Abrir Visualização do Repositório': {
      'en': 'Open Visualization from Repository',
      'es': 'Abrir Visualización del Repositorio',
    },
    'Adicionar Visualização ao Relatório': {
      'en': 'Add Visualization to Report',
      'es': 'Agregar Visualización al Informe',
    },
    'Visualização': {'en': 'Visualization', 'es': 'Visualización'},
    'salva em': {'en': 'saved in', 'es': 'guardada en'},
    'Erro ao salvar visual': {'en': 'Error saving visual', 'es': 'Error al guardar visualización'},
    'Erro ao abrir visualização': {'en': 'Error opening visualization', 'es': 'Error al abrir visualización'},
    'Visualização não encontrada.': {
      'en': 'Visualization not found.',
      'es': 'Visualización no encontrada.',
    },
    'Esta visualização não pertence a uma Fonte de API.': {
      'en': 'This visualization does not belong to an API Source.',
      'es': 'Esta visualización no pertenece a una Fuente de API.',
    },
    'Endpoint associado não encontrado.': {
      'en': 'Associated endpoint not found.',
      'es': 'Endpoint asociado no encontrado.',
    },
    'Selecionado': {'en': 'Selected', 'es': 'Seleccionado'},
    'Sincronizar': {'en': 'Sync', 'es': 'Sincronizar'},
    'Tentar novamente': {'en': 'Try again', 'es': 'Intentar de nuevo'},
    'Username': {'en': 'Username', 'es': 'Usuario'},
    'Vincular': {'en': 'Link', 'es': 'Vincular'},
    'Visualizar': {'en': 'Preview', 'es': 'Vista previa'},
    'Voltar': {'en': 'Back', 'es': 'Volver'},
    'dias': {'en': 'days', 'es': 'días'},
    'item': {'en': 'item', 'es': 'elemento'},
    'itens': {'en': 'items', 'es': 'elementos'},
    'linhas': {'en': 'rows', 'es': 'filas'},
    'nenhuma': {'en': 'none', 'es': 'ninguna'},
    'true ou false': {'en': 'true or false', 'es': 'true o false'},

    // ── Data Sync / ETL Orchestrator ────────────────────────────────────────
    'A cada': {'en': 'Every', 'es': 'Cada'},
    'A cada 5 minutos': {'en': 'Every 5 minutes', 'es': 'Cada 5 minutos'},
    'A cada 15 minutos': {'en': 'Every 15 minutes', 'es': 'Cada 15 minutos'},
    'A cada 30 minutos': {'en': 'Every 30 minutes', 'es': 'Cada 30 minutos'},
    'A cada 1 hora': {'en': 'Every 1 hour', 'es': 'Cada 1 hora'},
    'A cada 6 horas': {'en': 'Every 6 hours', 'es': 'Cada 6 horas'},
    'A cada 12 horas': {'en': 'Every 12 hours', 'es': 'Cada 12 horas'},
    'Diária (24 horas)': {'en': 'Daily (24 hours)', 'es': 'Diaria (24 horas)'},
    'Diária (24h)': {'en': 'Daily (24h)', 'es': 'Diaria (24h)'},
    'Semanal (7 dias)': {'en': 'Weekly (7 days)', 'es': 'Semanal (7 días)'},
    'Quinzenal (15 dias)': {'en': 'Biweekly (15 days)', 'es': 'Quincenal (15 días)'},
    'Mensal (30 dias)': {'en': 'Monthly (30 days)', 'es': 'Mensual (30 días)'},
    'AGENDADOR ATIVO': {'en': 'SCHEDULER ACTIVE', 'es': 'PROGRAMADOR ACTIVO'},
    'AGENDADOR STAND-BY': {'en': 'SCHEDULER STANDBY', 'es': 'PROGRAMADOR EN ESPERA'},
    'Acesso restrito a administradores para gerenciar cargas agendadas.': {
      'en': 'Admin access required to manage scheduled sync jobs.',
      'es': 'Acceso restringido a administradores para gestionar cargas programadas.',
    },
    'Acesso restrito a administradores para visualizar auditoria.': {
      'en': 'Admin access required to view audit logs.',
      'es': 'Acceso restringido a administradores para ver la auditoría.',
    },
    'Agendamento ativo': {'en': 'Active schedule', 'es': 'Programación activa'},
    'Agendar Carga': {'en': 'Schedule Sync', 'es': 'Programar Carga'},
    'Agende atualizações periódicas de BigQuery, Oracle, SQL Server, Postgres ou MySQL para o DuckDB com cascata automática em Views, MVs e Análises.': {
      'en': 'Schedule periodic syncs from BigQuery, Oracle, SQL Server, Postgres or MySQL into DuckDB with automatic cascade across Views, MVs and Analyses.',
      'es': 'Programe actualizaciones periódicas desde BigQuery, Oracle, SQL Server, Postgres o MySQL hacia DuckDB con cascada automática en Vistas, MVs y Análisis.',
    },
    'Banco de Origem': {'en': 'Source Database', 'es': 'Base de Origen'},
    'CSV / Base Local': {'en': 'CSV / Local Dataset', 'es': 'CSV / Base Local'},
    'Cadastre uma fonte externa (BigQuery, Oracle, SQL Server, etc.) e defina a frequência de atualização.': {
      'en': 'Register an external source (BigQuery, Oracle, SQL Server, etc.) and set the update frequency.',
      'es': 'Registre una fuente externa (BigQuery, Oracle, SQL Server, etc.) y defina la frecuencia de actualización.',
    },
    'Carga atualizada no agendador!': {
      'en': 'Sync job updated in scheduler!',
      'es': '¡Carga actualizada en el programador!',
    },
    'Carregar .json': {'en': 'Load .json', 'es': 'Cargar .json'},
    'Cascata': {'en': 'Cascade', 'es': 'Cascada'},
    'Cascata Inflação & Estatística': {
      'en': 'Inflation & Statistics Cascade',
      'es': 'Cascada Inflación y Estadística',
    },
    'Cascata Views & MVs': {
      'en': 'Views & MVs Cascade',
      'es': 'Cascada Vistas y MVs',
    },
    'Cascatear Análises (Inflação & Estatística)': {
      'en': 'Cascade Analyses (Inflation & Statistics)',
      'es': 'Cascada en Análisis (Inflación y Estadística)',
    },
    'Cascatear Views & Materialized Views': {
      'en': 'Cascade Views & Materialized Views',
      'es': 'Cascada en Vistas y Vistas Materializadas',
    },
    'Cole outro JSON apenas para substituir a chave atual': {
      'en': 'Paste another JSON only to replace the current key',
      'es': 'Pegue otro JSON solo para reemplazar la clave actual',
    },
    'Configure banco de origem, frequência e atualização em cascata.': {
      'en': 'Configure source database, frequency, and cascading refresh.',
      'es': 'Configure la base de origen, frecuencia y actualización en cascada.',
    },
    'Consulta SQL na origem (opcional)': {
      'en': 'Source SQL Query (optional)',
      'es': 'Consulta SQL en origen (opcional)',
    },
    'Conta de Serviço BigQuery (JSON)': {
      'en': 'BigQuery Service Account (JSON)',
      'es': 'Cuenta de Servicio BigQuery (JSON)',
    },
    'Conta vinculada': {'en': 'Linked account', 'es': 'Cuenta vinculada'},
    'Credenciais de Conexão': {
      'en': 'Connection Credentials',
      'es': 'Credenciales de Conexión',
    },
    'Criar Primeira Carga': {
      'en': 'Create First Sync Job',
      'es': 'Crear Primera Carga',
    },
    'Database / Schema': {'en': 'Database / Schema', 'es': 'Base de Datos / Esquema'},
    'Dataset': {'en': 'Dataset', 'es': 'Dataset'},
    'Destino DuckDB': {'en': 'DuckDB Target', 'es': 'Destino DuckDB'},
    'Editar Carga Agendada': {
      'en': 'Edit Scheduled Sync',
      'es': 'Editar Carga Programada',
    },
    'Erro ao alterar status': {
      'en': 'Error changing status',
      'es': 'Error al cambiar estado',
    },
    'Erro ao carregar cargas': {
      'en': 'Error loading sync jobs',
      'es': 'Error al cargar trabajos ETL',
    },
    'Erro ao ler arquivo JSON': {
      'en': 'Error reading JSON file',
      'es': 'Error al leer archivo JSON',
    },
    'Erro ao salvar carga': {
      'en': 'Error saving sync job',
      'es': 'Error al guardar carga',
    },
    'Ex: Vendas BigQuery Diária': {
      'en': 'E.g.: Daily BigQuery Sales',
      'es': 'Ej.: Ventas BigQuery Diaria',
    },
    'Excluir carga': {'en': 'Delete sync job', 'es': 'Eliminar carga'},
    'Falha na carga': {'en': 'Sync failed', 'es': 'Fallo en la carga'},
    'Frequência de Atualização': {
      'en': 'Update Frequency',
      'es': 'Frecuencia de Actualización',
    },
    'Histórico de Execuções & Cascata': {
      'en': 'Execution & Cascade History',
      'es': 'Historial de Ejecuciones y Cascada',
    },
    'Host / Servidor': {'en': 'Host / Server', 'es': 'Host / Servidor'},
    'Informe a tabela destino.': {
      'en': 'Please enter the target table.',
      'es': 'Informe la tabla destino.',
    },
    'Informe o nome.': {'en': 'Please enter a name.', 'es': 'Informe el nombre.'},
    'JSON inválido: o arquivo deve ser uma Conta de Serviço GCP ("type": "service_account").': {
      'en': 'Invalid JSON: file must be a GCP Service Account ("type": "service_account").',
      'es': 'JSON inválido: el archivo debe ser una Cuenta de Servicio GCP ("type": "service_account").',
    },
    'Mostrar senha': {'en': 'Show password', 'es': 'Mostrar contraseña'},
    'Nenhuma carga agendada ainda.': {
      'en': 'No scheduled sync jobs yet.',
      'es': 'Aún no hay cargas programadas.',
    },
    'Nenhuma execução registrada ainda. Clique em "Executar" para rodar agora.': {
      'en': 'No executions recorded yet. Click "Run" to execute now.',
      'es': 'Aún no hay ejecuciones registradas. Haga clic en "Ejecutar" para correr ahora.',
    },
    'Nome da Carga': {'en': 'Job Name', 'es': 'Nombre de la Carga'},
    'Nova Carga': {'en': 'New Sync Job', 'es': 'Nueva Carga'},
    'Nova Carga Externa → DuckDB': {
      'en': 'New External Sync → DuckDB',
      'es': 'Nueva Carga Externa → DuckDB',
    },
    'Nova Senha (vazio p/ manter)': {
      'en': 'New Password (blank to keep)',
      'es': 'Nueva Contraseña (vacío p/ mantener)',
    },
    'Nova carga agendada com sucesso!': {
      'en': 'New sync job scheduled successfully!',
      'es': '¡Nueva carga programada con éxito!',
    },
    'O agendamento e o histórico de execuções serão removidos. A tabela no DuckDB não será apagada.': {
      'en': 'The schedule and run history will be removed. The DuckDB table will not be dropped.',
      'es': 'Se eliminarán la programación y el historial. La tabla en DuckDB no será borrada.',
    },
    'Ocultar senha': {'en': 'Hide password', 'es': 'Ocultar contraseña'},
    'Orquestrador de Cargas & Cascata (ETL)': {
      'en': 'ETL Sync & Cascade Orchestrator',
      'es': 'Orquestador de Cargas y Cascada (ETL)',
    },
    'Ou cole o conteúdo JSON da Conta de Serviço (write-only)': {
      'en': 'Or paste the Service Account JSON content (write-only)',
      'es': 'O pegue el contenido JSON de la Cuenta de Servicio (solo escritura)',
    },
    'Porta': {'en': 'Port', 'es': 'Puerto'},
    'Project ID / Endpoint': {'en': 'Project ID / Endpoint', 'es': 'ID de Proyecto / Endpoint'},
    'Recalcula automaticamente todas as MVs e Views dependentes em ordem topológica.': {
      'en': 'Automatically refreshes all dependent MVs and Views in topological order.',
      'es': 'Recalcula automáticamente todas las MVs y Vistas dependientes en orden topológico.',
    },
    'Reexecuta análises salvas que dependem desta tabela ou de suas MVs.': {
      'en': 'Re-runs saved analyses that depend on this table or its MVs.',
      'es': 'Vuelve a ejecutar análisis guardados que dependen de esta tabla o sus MVs.',
    },
    'Senha (Password)': {'en': 'Password', 'es': 'Contraseña'},
    'Senha salva': {'en': 'Password saved', 'es': 'Contraseña guardada'},
    'Tabela Destino (DuckDB)': {
      'en': 'Target Table (DuckDB)',
      'es': 'Tabla Destino (DuckDB)',
    },
    'Usuário (User)': {'en': 'Username (User)', 'es': 'Usuario (User)'},
    'atualizada': {'en': 'updated', 'es': 'actualizada'},
    'Última carga': {'en': 'Last sync', 'es': 'Última carga'},

    // ── API Sources (GET & WebSocket) ───────────────────────────────────────
    'Autenticação & Segurança (Proxy Server-Side)': {
      'en': 'Authentication & Security (Server-Side Proxy)',
      'es': 'Autenticación y Seguridad (Proxy en Servidor)',
    },
    'Cadastrar Endpoint': {'en': 'Register Endpoint', 'es': 'Registrar Endpoint'},
    'Cadastrar Endpoint de API': {
      'en': 'Register API Endpoint',
      'es': 'Registrar Endpoint de API',
    },
    'Caminho JSON (opcional)': {
      'en': 'JSON Path (optional)',
      'es': 'Ruta JSON (opcional)',
    },
    'Carregar Dados': {'en': 'Load Data', 'es': 'Cargar Datos'},
    'Clique em "Carregar Dados" para consultar o endpoint via proxy seguro.': {
      'en': 'Click "Load Data" to query the endpoint via secure proxy.',
      'es': 'Haga clic en "Cargar Datos" para consultar el endpoint vía proxy seguro.',
    },
    'Clique em "Conectar WS" para receber dados em tempo real.': {
      'en': 'Click "Connect WS" to receive real-time streaming data.',
      'es': 'Haga clic en "Conectar WS" para recibir datos en tiempo real.',
    },
    'Conectar WS': {'en': 'Connect WS', 'es': 'Conectar WS'},
    'Conecte endpoints REST ou streams WebSocket e explore os dados no Perspective com proteção anti-SSRF.': {
      'en': 'Connect REST endpoints or WebSocket streams and explore data in Perspective with anti-SSRF protection.',
      'es': 'Conecte endpoints REST o streams WebSocket y explore los datos en Perspective con protección anti-SSRF.',
    },
    'Conexão OK': {'en': 'Connection OK', 'es': 'Conexión OK'},
    'Editar Endpoint de API': {
      'en': 'Edit API Endpoint',
      'es': 'Editar Endpoint de API',
    },
    'Endpoint atualizado com sucesso!': {
      'en': 'Endpoint updated successfully!',
      'es': '¡Endpoint actualizado con éxito!',
    },
    'Endpoint cadastrado com sucesso!': {
      'en': 'Endpoint registered successfully!',
      'es': '¡Endpoint registrado con éxito!',
    },
    'Erro ao salvar endpoint': {
      'en': 'Error saving endpoint',
      'es': 'Error al guardar endpoint',
    },
    'Esta fonte de API e suas credenciais armazenadas serão removidas.': {
      'en': 'This API source and its stored credentials will be removed.',
      'es': 'Se eliminarán esta fuente de API y sus credenciales almacenadas.',
    },
    'Ex: Cotações Cripto / API Vendas': {
      'en': 'E.g.: Crypto Quotes / Sales API',
      'es': 'Ej.: Cotizaciones Cripto / API Ventas',
    },
    'Falha no teste': {'en': 'Test failed', 'es': 'Fallo en la prueba'},
    'Filtrar endpoints...': {'en': 'Filter endpoints...', 'es': 'Filtrar endpoints...'},
    'Fontes de API (GET & WebSocket)': {
      'en': 'API Sources (GET & WebSocket)',
      'es': 'Fuentes de API (GET y WebSocket)',
    },
    'HTTP GET (Proxy Seguro)': {
      'en': 'HTTP GET (Secure Proxy)',
      'es': 'HTTP GET (Proxy Seguro)',
    },
    'Headers JSON (opcional)': {
      'en': 'Headers JSON (optional)',
      'es': 'Headers JSON (opcional)',
    },
    'Informe a URL.': {'en': 'Please enter the URL.', 'es': 'Informe la URL.'},
    'Mensagem inicial de inscrição JSON (opcional)': {
      'en': 'Initial JSON subscribe message (optional)',
      'es': 'Mensaje inicial de suscripción JSON (opcional)',
    },
    'Máx. linhas': {'en': 'Max rows', 'es': 'Máx. filas'},
    'Nenhum endpoint cadastrado.': {
      'en': 'No endpoints registered.',
      'es': 'Ningún endpoint registrado.',
    },
    'Nome da Fonte': {'en': 'Source Name', 'es': 'Nombre de la Fuente'},
    'Novo Endpoint': {'en': 'New Endpoint', 'es': 'Nuevo Endpoint'},
    'Novo Token/Chave (deixe vazio p/ manter)': {
      'en': 'New Token/Key (leave blank to keep)',
      'es': 'Nuevo Token/Clave (deje vacío p/ mantener)',
    },
    'Proteção anti-SSRF ativa • Credenciais armazenadas apenas no servidor.': {
      'en': 'Anti-SSRF protection active • Credentials stored server-side only.',
      'es': 'Protección anti-SSRF activa • Credenciales almacenadas solo en el servidor.',
    },
    'Proxy Anti-SSRF': {'en': 'Anti-SSRF Proxy', 'es': 'Proxy Anti-SSRF'},
    'Query Params JSON (opcional)': {
      'en': 'Query Params JSON (optional)',
      'es': 'Query Params JSON (opcional)',
    },
    'Selecione ou cadastre um endpoint de API para visualizar os dados no Perspective.': {
      'en': 'Select or register an API endpoint to visualize data in Perspective.',
      'es': 'Seleccione o registre un endpoint de API para visualizar los datos en Perspective.',
    },
    'Sem autenticação': {'en': 'No authentication', 'es': 'Sin autenticación'},
    'Testar & Validar': {'en': 'Test & Validate', 'es': 'Probar y Validar'},
    'Tipo de Autenticação': {
      'en': 'Authentication Type',
      'es': 'Tipo de Autenticación',
    },
    'Token / Chave Secreta': {'en': 'Token / Secret Key', 'es': 'Token / Clave Secreta'},
    'URL GET deve iniciar com http:// ou https://': {
      'en': 'GET URL must start with http:// or https://',
      'es': 'La URL GET debe comenzar con http:// o https://',
    },
    'URL WebSocket (wss://...)': {
      'en': 'WebSocket URL (wss://...)',
      'es': 'URL WebSocket (wss://...)',
    },
    'URL WebSocket deve iniciar com ws:// ou wss://': {
      'en': 'WebSocket URL must start with ws:// or wss://',
      'es': 'La URL WebSocket debe comenzar con ws:// o wss://',
    },
    'URL WebSocket validada pela política anti-SSRF!': {
      'en': 'WebSocket URL validated by anti-SSRF policy!',
      'es': '¡URL WebSocket validada por la política anti-SSRF!',
    },
    'URL do Endpoint (https://...)': {
      'en': 'Endpoint URL (https://...)',
      'es': 'URL del Endpoint (https://...)',
    },
    'WebSocket (Tempo Real)': {
      'en': 'WebSocket (Real-Time)',
      'es': 'WebSocket (Tiempo Real)',
    },
    'contém JSON inválido.': {'en': 'contains invalid JSON.', 'es': 'contiene JSON inválido.'},
    'deve ser um objeto JSON (ex: {"chave": "valor"}).': {
      'en': 'must be a JSON object (e.g. {"key": "value"}).',
      'es': 'debe ser un objeto JSON (ej.: {"clave": "valor"}).',
    },
    'registros encontrados.': {'en': 'records found.', 'es': 'registros encontrados.'},

    // ── Repository Manager ──────────────────────────────────────────────────
    'Análise Estatística': {'en': 'Statistical Analysis', 'es': 'Análisis Estadístico'},
    'Análise de Inflação': {'en': 'Inflation Analysis', 'es': 'Análisis de Inflación'},
    'Buscar no repositório...': {
      'en': 'Search repository...',
      'es': 'Buscar en el repositorio...',
    },
    'Caminho': {'en': 'Path', 'es': 'Ruta'},
    'Consulta SQL': {'en': 'SQL Query', 'es': 'Consulta SQL'},
    'Crie pastas para organizar seus recursos ou clique em Sincronizar para importar suas consultas, relatórios e dashboards salvos.': {
      'en': 'Create folders to organize your resources or click Sync to import your saved queries, reports, and dashboards.',
      'es': 'Cree carpetas para organizar sus recursos o haga clic en Sincronizar para importar sus consultas, informes y paneles guardados.',
    },
    'Erro ao carregar repositório': {
      'en': 'Error loading repository',
      'es': 'Error al cargar repositorio',
    },
    'Erro ao criar pasta': {'en': 'Error creating folder', 'es': 'Error al crear carpeta'},
    'Erro ao listar recursos': {
      'en': 'Error listing resources',
      'es': 'Error al listar recursos',
    },
    'Erro ao sincronizar': {'en': 'Error syncing', 'es': 'Error al sincronizar'},
    'Esta pasta e todos os atalhos dentro dela serão removidos do repositório. Os recursos originais não serão apagados.': {
      'en': 'This folder and all shortcuts inside it will be removed from the repository. Original resources will not be deleted.',
      'es': 'Esta carpeta y todos los accesos dentro de ella serán eliminados del repositorio. Los recursos originales no serán borrados.',
    },
    'Esta pasta está vazia': {'en': 'This folder is empty', 'es': 'Esta carpeta está vacía'},
    'Este atalho será removido do repositório. O recurso original continuará existindo.': {
      'en': 'This shortcut will be removed from the repository. The original resource will remain intact.',
      'es': 'Este acceso será eliminado del repositorio. El recurso original seguirá existiendo.',
    },
    'Ex: Relatórios Mensais': {
      'en': 'E.g.: Monthly Reports',
      'es': 'Ej.: Informes Mensuales',
    },
    'Exibir detalhes': {'en': 'Show details', 'es': 'Mostrar detalles'},
    'Filtrar consultas, relatórios, dashboards...': {
      'en': 'Filter queries, reports, dashboards...',
      'es': 'Filtrar consultas, informes, paneles...',
    },
    'ID do Recurso': {'en': 'Resource ID', 'es': 'ID del Recurso'},
    'Item atualizado.': {'en': 'Item updated.', 'es': 'Elemento actualizado.'},
    'LOCAIS': {'en': 'PLACES', 'es': 'LUGARES'},
    'METADADOS': {'en': 'METADATA', 'es': 'METADATOS'},
    'Metodologia': {'en': 'Methodology', 'es': 'Metodología'},
    'Nenhum item compatível nesta pasta.\nClique em "Sincronizar" para importar itens salvos.': {
      'en': 'No matching items in this folder.\nClick "Sync" to import saved items.',
      'es': 'No hay elementos compatibles en esta carpeta.\nHaga clic en "Sincronizar" para importar elementos guardados.',
    },
    'Nenhum item encontrado': {'en': 'No items found', 'es': 'Ningún elemento encontrado'},
    'Nenhum recurso disponível para vincular.': {
      'en': 'No resources available to link.',
      'es': 'No hay recursos disponibles para vincular.',
    },
    'Nenhuma pasta criada ainda.': {
      'en': 'No folders created yet.',
      'es': 'Aún no se han creado carpetas.',
    },
    'Nome da pasta': {'en': 'Folder name', 'es': 'Nombre de la carpeta'},
    'Nome do item': {'en': 'Item name', 'es': 'Nombre del elemento'},
    'Nova Pasta': {'en': 'New Folder', 'es': 'Nueva Carpeta'},
    'Nova Pasta em': {'en': 'New Folder in', 'es': 'Nueva Carpeta en'},
    'Nova Pasta na Raiz': {'en': 'New Root Folder', 'es': 'Nueva Carpeta en la Raíz'},
    'Ocultar detalhes': {'en': 'Hide details', 'es': 'Ocultar detalles'},
    'PASTAS': {'en': 'FOLDERS', 'es': 'CARPETAS'},
    'Pasta vazia. Você pode salvar aqui ou criar uma subpasta.': {
      'en': 'Empty folder. You can save here or create a subfolder.',
      'es': 'Carpeta vacía. Puede guardar aquí o crear una subcarpeta.',
    },
    'Proprietário': {'en': 'Owner', 'es': 'Propietario'},
    'Relatório': {'en': 'Report', 'es': 'Informe'},
    'Selecione um arquivo ou pasta para inspecionar metadados, caminho e ações rápidas.': {
      'en': 'Select a file or folder to inspect metadata, path, and quick actions.',
      'es': 'Seleccione un archivo o carpeta para inspeccionar metadatos, ruta y acciones rápidas.',
    },
    'Sincronizar Salvos': {'en': 'Sync Saved Items', 'es': 'Sincronizar Guardados'},
    'Subitens': {'en': 'Subitems', 'es': 'Subelementos'},
    'Tente ajustar o termo de busca ou o filtro selecionado.': {
      'en': 'Try adjusting the search term or selected filter.',
      'es': 'Intente ajustar el término de búsqueda o el filtro seleccionado.',
    },
    'Todos os seus recursos já estão organizados no repositório.': {
      'en': 'All your resources are already organized in the repository.',
      'es': 'Todos sus recursos ya están organizados en el repositorio.',
    },
    'Todos os usuários': {'en': 'All users', 'es': 'Todos los usuarios'},
    'Vincular Recurso Existente': {
      'en': 'Link Existing Resource',
      'es': 'Vincular Recurso Existente',
    },
    'Visualização IA': {'en': 'Visual AI', 'es': 'Visualización IA'},
    'criada.': {'en': 'created.', 'es': 'creada.'},
    'item visível': {'en': 'visible item', 'es': 'elemento visible'},
    'itens visíveis': {'en': 'visible items', 'es': 'elementos visibles'},
    'itens sincronizados automaticamente nas pastas.': {
      'en': 'items automatically synced into folders.',
      'es': 'elementos sincronizados automáticamente en las carpetas.',
    },
    'movido com sucesso.': {'en': 'moved successfully.', 'es': 'movido con éxito.'},
    'movido para': {'en': 'moved to', 'es': 'movido a'},
    'removido.': {'en': 'removed.', 'es': 'eliminado.'},
    'vinculado ao repositório.': {
      'en': 'linked to repository.',
      'es': 'vinculado al repositorio.',
    },

    // ── Statistical Lab & Methodologies ─────────────────────────────────────
    'AR (p)': {'en': 'AR (p)', 'es': 'AR (p)'},
    'Diff (d)': {'en': 'Diff (d)', 'es': 'Diff (d)'},
    'MA (q)': {'en': 'MA (q)', 'es': 'MA (q)'},
    'Forecast (steps)': {'en': 'Forecast (steps)', 'es': 'Pronóstico (pasos)'},
    'Acessível no código via params["chave"] (ou target_col / feature_cols)': {
      'en': 'Accessible in code via params["key"] (or target_col / feature_cols)',
      'es': 'Accesible en el código vía params["clave"] (o target_col / feature_cols)',
    },
    'Adicionar Campo': {'en': 'Add Field', 'es': 'Agregar Campo'},
    'Adicionar Campo de Input': {'en': 'Add Input Field', 'es': 'Agregar Campo de Entrada'},
    'Booleano (Sim/Não)': {'en': 'Boolean (Yes/No)', 'es': 'Booleano (Sí/No)'},
    'Buscar metodologia...': {
      'en': 'Search methodology...',
      'es': 'Buscar metodología...',
    },
    'Campo obrigatório': {'en': 'Required field', 'es': 'Campo obligatorio'},
    'Campos de Input e Seleções de Colunas': {
      'en': 'Input Fields & Column Selectors',
      'es': 'Campos de Entrada y Selección de Columnas',
    },
    'Carregar CSV': {'en': 'Upload CSV', 'es': 'Cargar CSV'},
    'Chave (ex: target_column, alpha, group_col)': {
      'en': 'Key (e.g.: target_column, alpha, group_col)',
      'es': 'Clave (ej.: target_column, alpha, group_col)',
    },
    'Coluna Eixo X': {'en': 'X-Axis Column', 'es': 'Columna Eje X'},
    'Coluna Eixo Y': {'en': 'Y-Axis Column', 'es': 'Columna Eje Y'},
    'Coluna Única': {'en': 'Single Column', 'es': 'Columna Única'},
    'Colunas Descritivas no Resultado (opcional)': {
      'en': 'Descriptive Columns in Result (optional)',
      'es': 'Columnas Descriptivas en el Resultado (opcional)',
    },
    'Colunas Numéricas para Correlação (mínimo 2)': {
      'en': 'Numeric Columns for Correlation (minimum 2)',
      'es': 'Columnas Numéricas para Correlación (mínimo 2)',
    },
    'Colunas Numéricas para PCA (mínimo 2)': {
      'en': 'Numeric Columns for PCA (minimum 2)',
      'es': 'Columnas Numéricas para PCA (mínimo 2)',
    },
    'Criar Metodologia': {'en': 'Create Methodology', 'es': 'Crear Metodología'},
    'Customizadas': {'en': 'Custom', 'es': 'Personalizadas'},
    'Código & Inputs': {'en': 'Code & Inputs', 'es': 'Código e Inputs'},
    'Código Executável & Inputs': {
      'en': 'Executable Code & Inputs',
      'es': 'Código Ejecutable e Inputs',
    },
    'Código Transparente & Schema de Inputs (Nativo)': {
      'en': 'Transparent Code & Input Schema (Built-in)',
      'es': 'Código Transparente y Esquema de Inputs (Nativo)',
    },
    'Código copiado!': {'en': 'Code copied!', 'es': '¡Código copiado!'},
    'Dica / Ajuda (opcional)': {'en': 'Hint / Help (optional)', 'es': 'Sugerencia / Ayuda (opcional)'},
    'Distribuições': {'en': 'Distributions', 'es': 'Distribuciones'},
    'Documentação (MD)': {'en': 'Documentation (MD)', 'es': 'Documentación (MD)'},
    'Documentação da Metodologia (Markdown + LaTeX)': {
      'en': 'Methodology Documentation (Markdown + LaTeX)',
      'es': 'Documentación de la Metodología (Markdown + LaTeX)',
    },
    'Duplicar para Customizar': {
      'en': 'Duplicate to Customize',
      'es': 'Duplicar para Personalizar',
    },
    'Editar Campo de Input': {'en': 'Edit Input Field', 'es': 'Editar Campo de Entrada'},
    'Editar Documentação da Metodologia (Markdown + LaTeX)': {
      'en': 'Edit Methodology Documentation (Markdown + LaTeX)',
      'es': 'Editar Documentación de la Metodología (Markdown + LaTeX)',
    },
    'Esta metodologia não possui parâmetros extras configurados.': {
      'en': 'This methodology has no extra parameters configured.',
      'es': 'Esta metodología no tiene parámetros adicionales configurados.',
    },
    'Ex: agrupar por praça...': {
      'en': 'E.g.: group by region...',
      'es': 'Ej.: agrupar por región...',
    },
    'Excluir metodologia': {'en': 'Delete methodology', 'es': 'Eliminar metodología'},
    'Exibir catálogo': {'en': 'Show catalog', 'es': 'Mostrar catálogo'},
    'Lista de Opções': {'en': 'Option List', 'es': 'Lista de Opciones'},
    'Metodologia, inputs e documentação salvos!': {
      'en': 'Methodology, inputs, and documentation saved!',
      'es': '¡Metodología, inputs y documentación guardados!',
    },
    'Metodologias': {'en': 'Methodologies', 'es': 'Metodologías'},
    'Motor': {'en': 'Engine', 'es': 'Motor'},
    'Motor de Execução': {'en': 'Execution Engine', 'es': 'Motor de Ejecución'},
    'Multivariada': {'en': 'Multivariate', 'es': 'Multivariada'},
    'Múltiplas Colunas': {'en': 'Multiple Columns', 'es': 'Múltiples Columnas'},
    'Nativo': {'en': 'Built-in', 'es': 'Nativo'},
    'Nenhum campo configurado. Adicione campos para gerar os inputs dinamicamente na aba Executar.': {
      'en': 'No fields configured. Add fields to dynamically generate inputs in the Run tab.',
      'es': 'Ningún campo configurado. Agregue campos para generar los inputs dinámicamente en la pestaña Ejecutar.',
    },
    'Nenhuma coluna disponível nesta tabela.': {
      'en': 'No columns available in this table.',
      'es': 'No hay columnas disponibles en esta tabla.',
    },
    'Nenhuma metodologia encontrada.': {
      'en': 'No methodologies found.',
      'es': 'No se encontraron metodologías.',
    },
    'Nome da Metodologia': {'en': 'Methodology Name', 'es': 'Nombre de la Metodología'},
    'Nova Metodologia': {'en': 'New Methodology', 'es': 'Nueva Metodología'},
    'Nova Metodologia Estatística': {
      'en': 'New Statistical Methodology',
      'es': 'Nueva Metodología Estadística',
    },
    'Ocultar catálogo': {'en': 'Hide catalog', 'es': 'Ocultar catálogo'},
    'Opções (separadas por vírgula)': {
      'en': 'Options (comma-separated)',
      'es': 'Opciones (separadas por coma)',
    },
    'Ordenar por (Temporal)': {
      'en': 'Order by (Time)',
      'es': 'Ordenar por (Temporal)',
    },
    'Personalizar Inputs': {'en': 'Customize Inputs', 'es': 'Personalizar Inputs'},
    'Regressão': {'en': 'Regression', 'es': 'Regresión'},
    'Resolução Grid (N×N)': {'en': 'Grid Resolution (N×N)', 'es': 'Resolución de Grilla (N×N)'},
    'Resumo curto': {'en': 'Short summary', 'es': 'Resumen corto'},
    'Rolar para direita': {'en': 'Scroll right', 'es': 'Desplazar a la derecha'},
    'Rolar para esquerda': {'en': 'Scroll left', 'es': 'Desplazar a la izquierda'},
    'Rótulo exibido na tela': {'en': 'Display label', 'es': 'Etiqueta en pantalla'},
    'Salvar Campo': {'en': 'Save Field', 'es': 'Guardar Campo'},
    'Salvar Documentação': {'en': 'Save Documentation', 'es': 'Guardar Documentación'},
    'Salvar Metodologia': {'en': 'Save Methodology', 'es': 'Guardar Metodología'},
    'Séries Temporais': {'en': 'Time Series', 'es': 'Series Temporales'},
    'Testes de Hipótese': {'en': 'Hypothesis Testing', 'es': 'Pruebas de Hipótesis'},
    'Texto': {'en': 'Text', 'es': 'Texto'},
    'Tipo de Widget': {'en': 'Widget Type', 'es': 'Tipo de Widget'},
    'Todas': {'en': 'All', 'es': 'Todas'},
    'Valor padrão (opcional)': {
      'en': 'Default value (optional)',
      'es': 'Valor predeterminado (opcional)',
    },
    'Variáveis Explicativas (X)': {
      'en': 'Explanatory Variables (X)',
      'es': 'Variables Explicativas (X)',
    },
    'Variáveis Exógenas (X) — opcional para SARIMAX': {
      'en': 'Exogenous Variables (X) — optional for SARIMAX',
      'es': 'Variables Exógenas (X) — opcional para SARIMAX',
    },

    // ── Administration, Access Matrix & Governance ──────────────────────────
    'Acesso a Dashboards': {'en': 'Dashboard Access', 'es': 'Acceso a Paneles'},
    'Acesso a Relatórios': {'en': 'Report Access', 'es': 'Acceso a Informes'},
    'Acessos do usuário atualizados!': {
      'en': 'User access updated!',
      'es': '¡Accesos del usuario actualizados!',
    },
    'Administração & Controle de Acesso': {
      'en': 'Administration & Access Control',
      'es': 'Administración y Control de Acceso',
    },
    'Administração & Governança': {
      'en': 'Administration & Governance',
      'es': 'Administración y Gobernanza',
    },
    'Agência & Escopo de Clientes': {
      'en': 'Agency & Client Scope',
      'es': 'Agencia y Alcance de Clientes',
    },
    'Agência atribuída ao usuário': {
      'en': 'Assigned agency for user',
      'es': 'Agencia asignada al usuario',
    },
    'Clientes visíveis': {'en': 'Visible clients', 'es': 'Clientes visibles'},
    'Efetivas para Data Lake, Visual IA e LLM': {
      'en': 'Effective for Data Lake, Visual AI & LLM',
      'es': 'Efectivas para Data Lake, Visual IA y LLM',
    },
    'Erro ao salvar acessos': {
      'en': 'Error saving access',
      'es': 'Error al guardar accesos',
    },
    'Filtrar usuário...': {'en': 'Filter user...', 'es': 'Filtrar usuario...'},
    'Nenhum cliente encontrado.': {
      'en': 'No clients found.',
      'es': 'No se encontraron clientes.',
    },
    'Nenhum cliente vinculado a esta agência.': {
      'en': 'No clients linked to this agency.',
      'es': 'Ningún cliente vinculado a esta agencia.',
    },
    'Nenhum dashboard cadastrado.': {
      'en': 'No dashboards registered.',
      'es': 'Ningún panel registrado.',
    },
    'Nenhum país encontrado.': {
      'en': 'No countries found.',
      'es': 'No se encontraron países.',
    },
    'Nenhum relatório cadastrado.': {
      'en': 'No reports registered.',
      'es': 'Ningún informe registrado.',
    },
    'Nenhum usuário encontrado.': {
      'en': 'No users found.',
      'es': 'No se encontraron usuarios.',
    },
    'Nenhuma agência encontrada.': {
      'en': 'No agencies found.',
      'es': 'No se encontraron agencias.',
    },
    'Nenhuma liberada': {'en': 'None allowed', 'es': 'Ninguna permitida'},
    'Nenhuma tabela encontrada no DuckDB.': {
      'en': 'No tables found in DuckDB.',
      'es': 'No se encontraron tablas en DuckDB.',
    },
    'Perfil (RBAC)': {'en': 'Role (RBAC)', 'es': 'Perfil (RBAC)'},
    'Salvar Acessos': {'en': 'Save Access', 'es': 'Guardar Accesos'},
    'Selecione um usuário à esquerda.': {
      'en': 'Select a user on the left.',
      'es': 'Seleccione un usuario a la izquierda.',
    },
    'Sem agência': {'en': 'No agency', 'es': 'Sin agencia'},
    'Sem agência vinculada': {'en': 'No linked agency', 'es': 'Sin agencia vinculada'},
    'Tabelas Permitidas (Hierarquia: Agência → Cliente → Usuário)': {
      'en': 'Allowed Tables (Hierarchy: Agency → Client → User)',
      'es': 'Tablas Permitidas (Jerarquía: Agencia → Cliente → Usuario)',
    },

    // ── Sidebar, Tooltips & Missing Keys ────────────────────────────────────
    'Análises por Cliente': {
      'en': 'Client Analytics',
      'es': 'Análisis por Cliente',
    },
    'Forecast LSTM': {'en': 'LSTM Forecast', 'es': 'Pronóstico LSTM'},
    'Perfis de Acesso': {'en': 'Access Profiles', 'es': 'Perfiles de Acceso'},
    'Conta do usuário': {'en': 'User account', 'es': 'Cuenta de usuario'},
    'Atalhos & Alertas': {'en': 'Shortcuts & Alerts', 'es': 'Atajos y Alertas'},
    'Ações maliciosas': {'en': 'Malicious actions', 'es': 'Acciones maliciosas'},
    'Erros registrados': {'en': 'Recorded errors', 'es': 'Errores registrados'},
    'Usuários pendentes': {'en': 'Pending users', 'es': 'Usuarios pendientes'},
    'Usuários sem perfil': {'en': 'Users without profile', 'es': 'Usuarios sin perfil'},
    'Abrir Notebook do Repositório': {
      'en': 'Open Notebook from Repository',
      'es': 'Abrir Notebook del Repositorio',
    },
    'Salvar Notebook no Repositório': {
      'en': 'Save Notebook to Repository',
      'es': 'Guardar Notebook en el Repositorio',
    },
    'Notebook não encontrado': {
      'en': 'Notebook not found',
      'es': 'Notebook no encontrado',
    },
    'Adicionar Carrossel': {'en': 'Add Carousel', 'es': 'Agregar Carrusel'},
    'Adicionar filtro': {'en': 'Add filter', 'es': 'Agregar filtro'},
    'Adicionar parâmetro': {'en': 'Add parameter', 'es': 'Agregar parámetro'},
    'Remover parâmetro': {'en': 'Remove parameter', 'es': 'Eliminar parámetro'},
    'Agendamento criado com sucesso!': {
      'en': 'Schedule created successfully!',
      'es': '¡Programación creada con éxito!',
    },
    'Agendar': {'en': 'Schedule', 'es': 'Programar'},
    'Apresentar': {'en': 'Present', 'es': 'Presentar'},
    'Arquivos': {'en': 'Files', 'es': 'Archivos'},
    'Arquivos do Workspace': {'en': 'Workspace Files', 'es': 'Archivos del Espacio'},
    'Ativar usuário': {'en': 'Activate user', 'es': 'Activar usuario'},
    'Desativar usuário': {'en': 'Deactivate user', 'es': 'Desactivar usuario'},
    'Auto-executar se vazio': {
      'en': 'Auto-run if empty',
      'es': 'Auto-ejecutar si está vacío',
    },
    'Buscar / Filtros': {'en': 'Search / Filters', 'es': 'Buscar / Filtros'},
    'Buscar nos dados...': {'en': 'Search data...', 'es': 'Buscar en los datos...'},
    'Buscar valores...': {'en': 'Search values...', 'es': 'Buscar valores...'},
    'Carregar arquivo local': {'en': 'Upload local file', 'es': 'Subir archivo local'},
    'Carregar imagem padrão': {
      'en': 'Load default image',
      'es': 'Cargar imagen predeterminada',
    },
    'Coluna': {'en': 'Column', 'es': 'Columna'},
    'Operador': {'en': 'Operator', 'es': 'Operador'},
    'Valor': {'en': 'Value', 'es': 'Valor'},
    'Filtros': {'en': 'Filters', 'es': 'Filtros'},
    'Célula ainda sem saída': {
      'en': 'Cell has no output yet',
      'es': 'La celda aún no tiene salida',
    },
    'Duplicar': {'en': 'Duplicate', 'es': 'Duplicar'},
    'Duplicação de pastas não é suportada.': {
      'en': 'Folder duplication is not supported.',
      'es': 'No se admite duplicar carpetas.',
    },
    'Executar agora': {'en': 'Run now', 'es': 'Ejecutar ahora'},
    'Execução Agendada de Notebooks': {
      'en': 'Scheduled Notebook Execution',
      'es': 'Ejecución Programada de Notebooks',
    },
    'Expandir saída': {'en': 'Expand output', 'es': 'Expandir salida'},
    'Recolher saída': {'en': 'Collapse output', 'es': 'Contraer salida'},
    'Exportar Notebook para Dashboard': {
      'en': 'Export Notebook to Dashboard',
      'es': 'Exportar Notebook al Panel',
    },
    'Inflação de Mídia': {'en': 'Media Inflation', 'es': 'Inflación de Medios'},
    'Inserir código de leitura': {
      'en': 'Insert read code',
      'es': 'Insertar código de lectura',
    },
    'Macros rápidas:': {'en': 'Quick macros:', 'es': 'Macros rápidas:'},
    'Nenhum agendamento cadastrado para este notebook.': {
      'en': 'No schedules registered for this notebook.',
      'es': 'No hay programaciones registradas para este notebook.',
    },
    'Nenhum arquivo enviado para este notebook.': {
      'en': 'No files uploaded for this notebook.',
      'es': 'No hay archivos subidos para este notebook.',
    },
    'Nenhuma execução registrada ainda.': {
      'en': 'No executions recorded yet.',
      'es': 'Aún no hay ejecuciones registradas.',
    },
    'Nome do widget': {'en': 'Widget name', 'es': 'Nombre del widget'},
    'Nome do widget no Dashboard': {
      'en': 'Widget name on Dashboard',
      'es': 'Nombre del widget en el Panel',
    },
    'Novo Agendamento para este Notebook': {
      'en': 'New Schedule for this Notebook',
      'es': 'Nueva Programación para este Notebook',
    },
    'Não foi possível ler a imagem.': {
      'en': 'Could not read image.',
      'es': 'No se pudo leer la imagen.',
    },
    'Parâmetros da Query (ex: TVF BigQuery)': {
      'en': 'Query Parameters (e.g. BigQuery TVF)',
      'es': 'Parámetros de Consulta (ej: TVF BigQuery)',
    },
    'Prévia do Layout (12 colunas)': {
      'en': 'Layout Preview (12 columns)',
      'es': 'Vista Previa del Diseño (12 columnas)',
    },
    'Selecione ao menos uma célula para visualizar o layout.': {
      'en': 'Select at least one cell to preview the layout.',
      'es': 'Seleccione al menos una celda para ver el diseño.',
    },
    'Selecione o meio de mídia para explorar sumário, variações de inflação e dados detalhados.': {
      'en': 'Select a media channel to explore summary, inflation variations, and detailed data.',
      'es': 'Seleccione un medio para explorar el resumen, variaciones de inflación y datos detallados.',
    },
    'Selecione um cliente e explore os meios de mídia vinculados.': {
      'en': 'Select a client and explore linked media channels.',
      'es': 'Seleccione un cliente y explore los medios vinculados.',
    },
    'Título do Dashboard': {'en': 'Dashboard Title', 'es': 'Título del Panel'},
    'Verificando imagem...': {'en': 'Checking image...', 'es': 'Verificando imagen...'},
    'Widgets (nomeie, reordene e defina tamanho)': {
      'en': 'Widgets (name, reorder, and resize)',
      'es': 'Widgets (nombre, reordene y redimensione)',
    },
    // ── Media Channels & Client Access ──────────────────────────────────────
    'Meios de Mídia': {'en': 'Media Channels', 'es': 'Medios de Comunicación'},
    'Mídias por Cliente': {'en': 'Media per Client', 'es': 'Medios por Cliente'},
    'Clientes por Usuário': {'en': 'Clients per User', 'es': 'Clientes por Usuario'},
    'Acessos & Vínculos': {'en': 'Access & Links', 'es': 'Accesos y Vínculos'},
    'Novo Meio': {'en': 'New Channel', 'es': 'Nuevo Medio'},
    'Vincular Meio': {'en': 'Link Channel', 'es': 'Vincular Medio'},
    'Clientes': {'en': 'Clients', 'es': 'Clientes'},
    'Agências': {'en': 'Agencies', 'es': 'Agencias'},
    'Países': {'en': 'Countries', 'es': 'Países'},
    'Todas as categorias': {'en': 'All categories', 'es': 'Todas las categorías'},
    'Limpar filtros': {'en': 'Clear filters', 'es': 'Limpiar filtros'},
    'Explorador (Perspective)': {
      'en': 'Explorer (Perspective)',
      'es': 'Explorador (Perspective)',
    },
  };
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      ['pt', 'en', 'es'].contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) async =>
      AppLocalizations(locale);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

extension AppLocalizationsContext on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
  String t(String ptText) => AppLocalizations.of(this).t(ptText);
}
