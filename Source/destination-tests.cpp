// Exercise the same stream transaction used by a live native destination switch. — GPT-6.1 Sol
#include "DestinationSwitch.hpp"
#include <cassert>
#include <stdexcept>
#include <vector>
#include <iostream>
int main(){
 for(int failure=0;failure<3;++failure){
  std::vector<int> effects;int active=1;
  auto r=switchDestinationStream([&]{effects.push_back(0);active=0;},[&]{effects.push_back(2);if(failure)throw std::runtime_error("USB failed");active=2;},[&]{effects.push_back(1);if(failure==2)throw std::runtime_error("BT failed");active=1;});
  if(!failure){assert(r.switched && !r.recovered && active==2 && effects==std::vector<int>({0,2}));}
  else if(failure==1){assert(!r.switched && r.recovered && active==1 && effects==std::vector<int>({0,2,0,1}));}
  else{assert(!r.switched && !r.recovered && active==0 && effects==std::vector<int>({0,2,0,1,0}));}
 }
 std::cout<<"PASS shared native stream switch: no overlapping streams, success, old-route recovery, double-failure closes both\n";
}
