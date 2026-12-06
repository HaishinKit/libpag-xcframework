#include <libpag/pag/c/pag.h>
#include <libpag/pag/c/pag_disk_cache.h>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <vector>
#include <string>
#include <unistd.h>
int main(int argc, char** argv) {
  if (argc != 2) return 1;
  std::string cache = "/tmp/libpag-xcframework-decode-" + std::to_string(getpid());
  pag_disk_cache_set_cache_dir(cache.c_str());
  std::ifstream input(argv[1], std::ios::binary);
  std::vector<char> bytes((std::istreambuf_iterator<char>(input)), {});
  auto file = pag_file_load(bytes.data(), bytes.size(), "");
  if (!file) return 2;
  int w=pag_composition_get_width(file), h=pag_composition_get_height(file);
  auto decoder=pag_decoder_create(file,12.0f,320.0f/(w>h?w:h));
  pag_release(file);
  if (!decoder) return 3;
  w=pag_decoder_get_width(decoder); h=pag_decoder_get_height(decoder);
  std::vector<unsigned char> first(w*h*4), second(w*h*4);
  bool a=pag_decoder_read_frame(decoder,0,first.data(),w*4,pag_color_type_bgra_8888,pag_alpha_type_premultiplied);
  bool b=pag_decoder_read_frame(decoder,pag_decoder_get_num_frames(decoder)/2,second.data(),w*4,pag_color_type_bgra_8888,pag_alpha_type_premultiplied);
  int visible=0, transparent=0;
  for (size_t i=3;i<first.size();i+=4) { visible+=first[i]>0; transparent+=first[i]<255; }
  bool changed=first!=second;
  std::printf("%s: frames=%d,%d size=%dx%d visible=%d transparent=%d changed=%d\n",argv[1],a,b,w,h,visible,transparent,changed);
  pag_release(decoder);
  return a&&b&&visible&&changed?0:4;
}
