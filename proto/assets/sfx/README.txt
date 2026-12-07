1막 전투 효과음·배경음 시험작 (tools/sfx_synth.py 로 합성, 외부 음원 없음)
========================================================================

다시 만들기:  게임 폴더에서  python tools/sfx_synth.py
(numpy 만 필요. 고정 시드라 같은 파일이 다시 나온다. 소리 손볼 때는 스크립트의 s_xxx 함수를 고친다.)

형식: 효과음 44.1kHz 16bit mono WAV, 피크 -3dBFS 이하, 앞 1.5ms·뒤 12ms 이상 페이드.
      배경음 44.1kHz 16bit stereo WAV, 파일 끝이 처음으로 그대로 이어지는 루프(Godot 가져오기에서 Loop Mode=Forward, loop_begin=0, loop_end=끝).
게임 BGM은 이 WAV 원본에서 변환한 OGG Vorbis 파일로 재생하며 전체 구간을 반복한다.
기준 문서: content/act1-audio.md (id 는 이 문서를 따름, '신규'는 문서에 없던 공용 id).
재생 규칙(문서 3장): 무기 발사·적 피격·사망은 pitch_scale 0.92~1.08 랜덤, 보석은 연속 획득 시 1.00->1.45 상승.

[효과음 13종]  proto/assets/sfx/
id                                      길이(초)    피크dBFS  용도 / 문서 대응
sfx_enemy_hit                           0.140      -4.0  일반 적 피격(타격). 적 종류 무관 공용. 재생마다 pitch_scale 0.92~1.08  [문서 1-2 공용 피격]
sfx_enemy_die                           0.380      -4.0  일반 적 사망. 공용  [문서 1-2 공용 처치]
sfx_pickup_xp_gem                       0.120      -8.0  경험치 보석 줍기. 연속 획득 시 pitch_scale 1.00->1.45  [문서 1-4 그대로]
sfx_level_up                            0.700      -3.5  레벨업 3택1 카드 등장  [문서 1-4 그대로]
sfx_player_hurt                         0.250      -3.0  플레이어 피격  [문서 1-3 그대로]
sfx_boss_borg_spawn                 1.500      -3.0  보스 등장(보스전 개시). 중간보스 등장에 pitch_scale 1.1로 재사용 가능  [문서 1-3 그대로]
sfx_boss_borg_part_break            0.850      -3.0  보스 부위 파괴(엄니·등껍질 등)  [문서 1-3 그대로]
sfx_boss_borg_moonlit_charge        0.850      -3.0  보스 엄니 돌진 경고(moonlit_charge 예고 시작 시)  [문서 1-3 그대로(코드 패턴명 moonlit_charge)]
sfx_player_dash                         0.220      -5.0  플레이어 대시  [문서 1-3]
sfx_weapon_moonlight_slash_cast         0.220      -4.0  무기 slash(월광 검기) 발사  [문서 1-1 그대로]
sfx_weapon_starlight_dagger_cast        0.120      -5.0  무기 dagger(별빛 단검, 시작 무기) 투척  [문서 1-1 그대로]
sfx_weapon_guardian_rune_orb_cast       0.350      -6.0  수호의 룬 구슬 소환  [문서 1-1]
sfx_weapon_ancient_lightning_cast       0.400      -3.0  무기 ancient_lightning(고대 낙뢰) 낙하  [문서 1-1 그대로]

[배경음 루프 2곡]  proto/assets/bgm/
id                                      길이(초)    피크dBFS  용도
bgm_village                            44.651      -4.0  마을 허브(VillageHub). 86 BPM F장조 16마디, 하프·피아노·클라리넷·현 패드
bgm_act1_combat_early                  35.556      -4.0  전투(초반 구간 우선, 시험작). 108 BPM A단조 16마디, 기타·베이스·플루트·핸드드럼·탬버린·셰이커

한계(솔직히):
- 배경음은 배음 합성 악기라 실제 녹음 악기보다 납작하다. 분위기·템포·루프 확인용 시험작이고, 정식은 녹음/라이선스 음원으로 바꾸는 것을 권한다.
- 배경음 길이는 문서(마을 110초·전투 90초)보다 짧은 16마디(약 45초·36초)다. 같은 16마디가 반복되므로 오래 들으면 단조롭다.
- 효과음은 귀로 듣지 않고 파형·스펙트럼·엔벨로프 수치로 점검했다. 실제 게임 믹스에서 음량 균형은 다시 맞춰야 한다.
