// Runs register writes on ay_model.v, for make_ay_die.py. Writes the three levels at every clock
`timescale 100ns/1ns
module tb;
 reg clk=0; reg rst=1; reg bdir=1,bc1=1; reg [7:0] dout=8'hff; reg oe=1;
 wire [7:0] da = oe?dout:8'hzz; wire [3:0] a,b,c; wire [7:0] ioa,iob;
 ay_model u(.clk(clk),._rst(rst),.da(da),.bdir(bdir),.bc2(1'b1),.bc1(bc1),.a8(1'b1),._a9(1'b0),.ioa(ioa),.iob(iob),.test1(),.test2(1'b0),.ch_a(a),.ch_b(b),.ch_c(c));
 always #5 clk=~clk;
 integer f,o,r,n,t,ad,d,last; reg [1023:0] fn,on;
 initial begin
  if(!$value$plusargs("in=%s",fn)) $finish; if(!$value$plusargs("out=%s",on)) $finish; if(!$value$plusargs("len=%d",last)) $finish;
  f=$fopen(fn,"r"); o=$fopen(on,"w"); #33 rst=0; bdir=0; bc1=0; #3 oe=0; repeat(64) @(negedge clk); rst=1; n=0;
  r=$fscanf(f,"%d %d %d",t,ad,d);
  while(n<last) begin
   @(negedge clk);
   #1;
   if(r==3 && t==n) begin
     dout=ad; oe=1; #0.2 bdir=1; bc1=1; #0.5 bdir=0; bc1=0; #0.2 oe=0; #0.2;
     dout=d; oe=1; #0.2 bdir=1; #0.5 bdir=0; #0.2 oe=0;
     r=$fscanf(f,"%d %d %d",t,ad,d); end
   #2 $fdisplay(o,"%0d %0d %0d",a,b,c); n=n+1;
  end
  $finish; end
endmodule
