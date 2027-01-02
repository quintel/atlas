# frozen_string_literal: true

require 'spec_helper'

describe Atlas::Dataset::Derived do
  describe 'find by geo_id' do
    let(:dataset) { described_class.find(:groningen) }

    it 'returns the dataset' do
      expect(described_class.find_by_geo_id('test')).to eq(dataset)
    end
  end

  describe 'primary production' do
    let(:dataset) { described_class.find(:groningen) }

    it 'loads the parent dataset primary production CSV' do
      expect(dataset.primary_production.path).to eq(dataset.parent.primary_production.path)
    end
  end

  describe 'resolving files through multiple ancestors' do
    let(:dataset) { described_class.find(:winschoten) }

    it 'reads emissions from the immediate parent before the full dataset' do
      dataset.parent.dataset_dir.join('emissions.csv').write(<<~CSV)
        etm_sector,etm_subsector,use,ghg,year,unit,value
        Energy,Electricity and heat production,energetic,other_ghg,2023,kg CO2eq,10.0
      CSV

      expect(dataset.emissions.to_hash[:energy_electricity_and_heat_production_energetic_other_ghg])
        .to eq(10.0)
    end

    it 'falls back to the full dataset when neither derived dataset has the file' do
      expect(dataset.primary_production.path).to eq(dataset.parent.parent.primary_production.path)
    end
  end

  describe ' energy balance' do
    let(:grandchild_dataset) { described_class.find(:winschoten) }
    let(:dataset) { described_class.find(:groningen) }

    context 'when the dataset has its own energy balance' do
      it 'loads the parent dataset energy balance' do
        expect(grandchild_dataset.energy_balance).to eq(grandchild_dataset.parent.energy_balance)
      end
    end
  end

  describe 'full ancestor validation' do
    let(:dataset) { described_class.find(:groningen) }
    let(:grandchild_dataset) { described_class.find(:winschoten) }

    context 'when the dataset has a direct full ancestor' do
      before do
        allow(dataset).to receive(:graph_values).and_return(double(valid?: true, errors: {}))
      end

      it 'is valid' do
        expect(dataset).to be_valid
      end
    end

    context 'when the dataset has a grandparent full ancestor' do
      before do
        allow(grandchild_dataset).to receive(:graph_values).and_return(double(valid?: true, errors: {}))
      end

      it 'is valid' do
        expect(grandchild_dataset).to be_valid
      end
    end

    context 'when Dataset::Full.exists? returns false and no parent has a full ancestor' do
      before do
        allow(Atlas::Dataset::Full).to receive(:exists?).and_return(false)
        allow(dataset.parent).to receive(:has_full_parent?).and_return(false)
        allow(dataset).to receive(:graph_values).and_return(double(valid?: true, errors: {}))
      end

      it 'is not valid' do
        expect(dataset).not_to be_valid
        expect(dataset.errors_on(:base_dataset))
          .to include('has no Full parent')
      end
    end

    context 'when Dataset::Full.exists? returns false but the parent has a full ancestor' do
      before do
        allow(Atlas::Dataset::Full).to receive(:exists?).and_return(false)
        allow(dataset.parent).to receive(:has_full_parent?).and_return(true)
        allow(dataset).to receive(:graph_values).and_return(double(valid?: true, errors: {}))
      end

      it 'is still valid' do
        expect(dataset).to be_valid
      end
    end
  end

  describe 'attribute inheritance' do
    let(:parent)    { described_class.find(:groningen) }
    let(:grandchild) { described_class.find(:winschoten) }

    it 'overrides parent attributes if set' do
      expect(grandchild.number_of_busses).to eq(50.0)
    end
  end

  describe 'scaling inheritance' do
    let(:parent) { described_class.find(:groningen) }
    let(:child)  { described_class.find(:winschoten) }

    it 'uses its own scaling, not the parent scaling' do
      expect(child.scaling.area_attribute).to eq('number_of_residences')
      expect(child.scaling.value).to eq(1)
      expect(child.scaling.base_value).to eq(100)
      expect(child.scaling).not_to equal(parent.scaling)
    end
  end
end
