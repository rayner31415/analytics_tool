import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

/// Curated catalog of Material Symbols icons for Media Channels.
class MediaChannelIconOption {
  const MediaChannelIconOption({
    required this.name,
    required this.label,
    required this.icon,
  });

  final String name;
  final String label;
  final IconData icon;
}

const List<MediaChannelIconOption> mediaChannelIconOptions = [
  MediaChannelIconOption(name: 'campaign', label: 'Campanha', icon: Symbols.campaign),
  MediaChannelIconOption(name: 'tv', label: 'TV', icon: Symbols.tv),
  MediaChannelIconOption(name: 'live_tv', label: 'TV ao Vivo', icon: Symbols.live_tv),
  MediaChannelIconOption(name: 'connected_tv', label: 'CTV', icon: Symbols.connected_tv),
  MediaChannelIconOption(name: 'ads_click', label: 'Digital Ads', icon: Symbols.ads_click),
  MediaChannelIconOption(name: 'devices', label: 'Multi-tela', icon: Symbols.devices),
  MediaChannelIconOption(name: 'smartphone', label: 'Mobile', icon: Symbols.smartphone),
  MediaChannelIconOption(name: 'language', label: 'Web', icon: Symbols.language),
  MediaChannelIconOption(name: 'public', label: 'Global', icon: Symbols.public),
  MediaChannelIconOption(name: 'radio', label: 'Rádio', icon: Symbols.radio),
  MediaChannelIconOption(name: 'podcasts', label: 'Podcast', icon: Symbols.podcasts),
  MediaChannelIconOption(name: 'mic', label: 'Áudio / Mic', icon: Symbols.mic),
  MediaChannelIconOption(name: 'headphones', label: 'Streaming Áudio', icon: Symbols.headphones),
  MediaChannelIconOption(name: 'signpost', label: 'OOH / Placa', icon: Symbols.signpost),
  MediaChannelIconOption(name: 'directions_bus', label: 'Mobiliário / Ônibus', icon: Symbols.directions_bus),
  MediaChannelIconOption(name: 'stadium', label: 'Eventos / Estádio', icon: Symbols.stadium),
  MediaChannelIconOption(name: 'newspaper', label: 'Jornal / Impresso', icon: Symbols.newspaper),
  MediaChannelIconOption(name: 'menu_book', label: 'Revista', icon: Symbols.menu_book),
  MediaChannelIconOption(name: 'video_library', label: 'Vídeo', icon: Symbols.video_library),
  MediaChannelIconOption(name: 'movie', label: 'Cinema', icon: Symbols.movie),
  MediaChannelIconOption(name: 'smart_display', label: 'Display Vídeo', icon: Symbols.smart_display),
  MediaChannelIconOption(name: 'photo_camera', label: 'Social / Foto', icon: Symbols.photo_camera),
  MediaChannelIconOption(name: 'share', label: 'Social Media', icon: Symbols.share),
  MediaChannelIconOption(name: 'forum', label: 'Comunidade', icon: Symbols.forum),
  MediaChannelIconOption(name: 'mail', label: 'E-mail Mkt', icon: Symbols.mail),
  MediaChannelIconOption(name: 'rss_feed', label: 'Feed / Portal', icon: Symbols.rss_feed),
  MediaChannelIconOption(name: 'storefront', label: 'Varejo / PDV', icon: Symbols.storefront),
  MediaChannelIconOption(name: 'shopping_bag', label: 'Retail Media', icon: Symbols.shopping_bag),
  MediaChannelIconOption(name: 'music_note', label: 'Música', icon: Symbols.music_note),
  MediaChannelIconOption(name: 'trending_up', label: 'Performance', icon: Symbols.trending_up),
  MediaChannelIconOption(name: 'analytics', label: 'Analytics', icon: Symbols.analytics),
  MediaChannelIconOption(name: 'hub', label: 'Omnichannel', icon: Symbols.hub),
  MediaChannelIconOption(name: 'bolt', label: 'Programática', icon: Symbols.bolt),
  MediaChannelIconOption(name: 'palette', label: 'Criativo', icon: Symbols.palette),
  MediaChannelIconOption(name: 'auto_awesome', label: 'IA / Especial', icon: Symbols.auto_awesome),
  MediaChannelIconOption(name: 'search', label: 'Search / Busca', icon: Symbols.search),
];

final Map<String, IconData> _iconByName = {
  for (final opt in mediaChannelIconOptions) opt.name: opt.icon,
};

IconData resolveMediaChannelIcon(String? iconName) {
  if (iconName == null || iconName.trim().isEmpty) return Symbols.campaign;
  return _iconByName[iconName.trim()] ?? Symbols.campaign;
}

