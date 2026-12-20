// sha256_ref.svh - SIMULATION-ONLY independent SHA-256 / HMAC-SHA256 reference model (included by testbenches)
  // ---------------- independent SHA-256 / HMAC reference ----------------
  function automatic logic [31:0] rr(input logic [31:0] x, input int n); return (x >> n) | (x << (32 - n)); endfunction
  function automatic logic [31:0] small0(input logic [31:0] x);
    return {x[6:0], x[31:7]} ^ {x[17:0], x[31:18]} ^ (x >> 3);
  endfunction
  function automatic logic [31:0] small1(input logic [31:0] x);
    return {x[16:0], x[31:17]} ^ {x[18:0], x[31:19]} ^ (x >> 10);
  endfunction
  function automatic logic [31:0] big0(input logic [31:0] x);
    return {x[1:0], x[31:2]} ^ {x[12:0], x[31:13]} ^ {x[21:0], x[31:22]};
  endfunction
  function automatic logic [31:0] big1(input logic [31:0] x);
    return {x[5:0], x[31:6]} ^ {x[10:0], x[31:11]} ^ {x[24:0], x[31:25]};
  endfunction
  function automatic logic [31:0] K(input int i);
    case (i)
      0: return 32'h428a2f98;
      1: return 32'h71374491;
      2: return 32'hb5c0fbcf;
      3: return 32'he9b5dba5;
      4: return 32'h3956c25b;
      5: return 32'h59f111f1;
      6: return 32'h923f82a4;
      7: return 32'hab1c5ed5;
      8: return 32'hd807aa98;
      9: return 32'h12835b01;
      10: return 32'h243185be;
      11: return 32'h550c7dc3;
      12: return 32'h72be5d74;
      13: return 32'h80deb1fe;
      14: return 32'h9bdc06a7;
      15: return 32'hc19bf174;
      16: return 32'he49b69c1;
      17: return 32'hefbe4786;
      18: return 32'h0fc19dc6;
      19: return 32'h240ca1cc;
      20: return 32'h2de92c6f;
      21: return 32'h4a7484aa;
      22: return 32'h5cb0a9dc;
      23: return 32'h76f988da;
      24: return 32'h983e5152;
      25: return 32'ha831c66d;
      26: return 32'hb00327c8;
      27: return 32'hbf597fc7;
      28: return 32'hc6e00bf3;
      29: return 32'hd5a79147;
      30: return 32'h06ca6351;
      31: return 32'h14292967;
      32: return 32'h27b70a85;
      33: return 32'h2e1b2138;
      34: return 32'h4d2c6dfc;
      35: return 32'h53380d13;
      36: return 32'h650a7354;
      37: return 32'h766a0abb;
      38: return 32'h81c2c92e;
      39: return 32'h92722c85;
      40: return 32'ha2bfe8a1;
      41: return 32'ha81a664b;
      42: return 32'hc24b8b70;
      43: return 32'hc76c51a3;
      44: return 32'hd192e819;
      45: return 32'hd6990624;
      46: return 32'hf40e3585;
      47: return 32'h106aa070;
      48: return 32'h19a4c116;
      49: return 32'h1e376c08;
      50: return 32'h2748774c;
      51: return 32'h34b0bcb5;
      52: return 32'h391c0cb3;
      53: return 32'h4ed8aa4a;
      54: return 32'h5b9cca4f;
      55: return 32'h682e6ff3;
      56: return 32'h748f82ee;
      57: return 32'h78a5636f;
      58: return 32'h84c87814;
      59: return 32'h8cc70208;
      60: return 32'h90befffa;
      61: return 32'ha4506ceb;
      62: return 32'hbef9a3f7;
      63: return 32'hc67178f2;
      default: return 32'h0;
    endcase
  endfunction
  logic [7:0] mb [0:255]; int ml; logic [255:0] dig;
  task sha_ref();                                               // dig = SHA-256(mb[0..ml-1])
    logic [0:319][7:0] p;
    logic [0:7][31:0] H;
    logic [0:63][31:0] w;
    logic [31:0] a,b,c,d,e,f,g,h,t1,t2;
    logic [31:0] schedule2, schedule7, schedule15, schedule16;
    int nb, t, bk;
    logic [63:0] bits;
    nb = (ml + 9 + 63) / 64;
    for (int i = 0; i < 320; i++) p[i] = 8'h00;
    for (int i = 0; i < ml; i++) p[i] = mb[i];
    p[ml] = 8'h80;
    bits = 64'(ml) * 8; for (int i = 0; i < 8; i++) p[nb * 64 - 1 - i] = bits[8*i +: 8];
    H[0]=32'h6a09e667; H[1]=32'hbb67ae85; H[2]=32'h3c6ef372; H[3]=32'ha54ff53a; H[4]=32'h510e527f; H[5]=32'h9b05688c; H[6]=32'h1f83d9ab; H[7]=32'h5be0cd19;
    for (bk = 0; bk < nb; bk++) begin
      for (t = 0; t < 16; t++) w[t] = {p[bk*64+4*t], p[bk*64+4*t+1], p[bk*64+4*t+2], p[bk*64+4*t+3]};
      for (t = 16; t < 64; t++) begin
        schedule2 = w[t-2];
        schedule7 = w[t-7];
        schedule15 = w[t-15];
        schedule16 = w[t-16];
        t1 = small1(schedule2);
        t2 = small0(schedule15);
        w[t] = t1 + schedule7 + t2 + schedule16;
      end
      a=H[0]; b=H[1]; c=H[2]; d=H[3]; e=H[4]; f=H[5]; g=H[6]; h=H[7];
      for (t = 0; t < 64; t++) begin
        t1 = h + big1(e) + ((e & f) ^ (~e & g)) + K(t) + w[t];
        t2 = big0(a) + ((a & b) ^ (a & c) ^ (b & c));
        h=g; g=f; f=e; e=d+t1; d=c; c=b; b=a; a=t1+t2;
      end
      H[0]+=a; H[1]+=b; H[2]+=c; H[3]+=d; H[4]+=e; H[5]+=f; H[6]+=g; H[7]+=h;
    end
    dig = {H[0],H[1],H[2],H[3],H[4],H[5],H[6],H[7]};
  endtask
  logic [7:0] msgx [0:63]; int msgxl;
  task hmac_ref(input logic [255:0] k);                         // dig = HMAC-SHA256(k, msgx[0..msgxl-1])
    logic [255:0] inner;
    for (int i = 0; i < 64; i++) mb[i] = 8'h36;
    for (int i = 0; i < 32; i++) mb[i] = k[255 - 8*i -: 8] ^ 8'h36;
    for (int i = 0; i < msgxl; i++) mb[64 + i] = msgx[i];
    ml = 64 + msgxl; sha_ref(); inner = dig;
    for (int i = 0; i < 64; i++) mb[i] = 8'h5c;
    for (int i = 0; i < 32; i++) mb[i] = k[255 - 8*i -: 8] ^ 8'h5c;
    for (int i = 0; i < 32; i++) mb[64 + i] = inner[255 - 8*i -: 8];
    ml = 96; sha_ref();
  endtask
