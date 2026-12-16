// Deterministic, synthetic fixture. No Firebase or business service dependency.
class Nk13DemoReport {
  static Map<String,dynamic> create()=>{
    'demo':true,'from':'2000-01-01','to':'2000-01-03','phase':'DEMO','readOnly':true,
    'production':{'days':3,'completeDays':2,'complete':false,'production':null,'weightedRate':null,'mortality':null,'feedBags':null,'waterLiters':null,'lastEggClosing':150,'lastFeedClosing':12.5},
    'finance':{'inflow':6500,'outflow':2500,'net':4000,'entries':4},
    'rows':[
      {'date':'2000-01-01','status':'OK','production':70,'effectif':100,'rate':70.0,'mortality':0,'feedBags':1.5,'waterLiters':20,'broken':2,'spoiled':0,'eggOut':30,'eggClosing':80,'feedClosing':14.0,'inflow':5000,'outflow':2000,'net':3000,'entries':2},
      {'date':'2000-01-02','status':'INCOMPLETE','production':null,'inflow':0,'outflow':0,'net':0,'entries':0},
      {'date':'2000-01-03','status':'OK','production':75,'effectif':100,'rate':75.0,'mortality':0,'feedBags':1.5,'waterLiters':22,'broken':1,'spoiled':0,'eggOut':30,'eggClosing':150,'feedClosing':12.5,'inflow':1500,'outflow':500,'net':1000,'entries':2},
    ],
  };
}
